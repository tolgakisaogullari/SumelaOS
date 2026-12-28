# tests/test_wiki_team.ps1 - the PowerShell twin of sumela-wiki team (R1-20): show against the bash
# twin, byte for byte (stdout, stderr and exit code), under any culture.
#
#   t_ps_show_equals_bash_show     show, --all, --mine and --section from a base checkout, a task
#                                  branch with overlap flags, another developer's clone and a clone
#                                  without a dev key, over: base records fresh, stale and hidden by
#                                  age, my own old record, focus files (one per developer and
#                                  branch: stale, hidden, mine, one whose developer_key is not its
#                                  directory's), a closed record with an older pushed copy, a
#                                  reopened one, copies stamped ahead of the clock, hostile text
#                                  (controls, bidi, separators, secrets, a tab in an owner_key), my
#                                  own uncommitted work in a worktree, a local branch, a pending
#                                  focus line; the refusals (no base, --mine without a key, not a
#                                  git work tree) and the usage errors (run by bash for both)
#   t_ps_combining_marks           a combining mark (U+0301) right after the colon of a focus file's
#                                  developer_key: and branch: lines, and of a record's status: and a
#                                  repeated created: line (the review's M1: an ordinal IndexOf, in
#                                  this module and in lib/wiki-task.ps1's Get-WtFields)
#   t_ps_cache_shared              each twin reads the caches the other wrote (team-cache.tsv,
#                                  team-stat.tsv, in the worktree's git directory) and writes the same
#                                  bytes; a run that finds them valid rewrites neither; a base whose
#                                  tree changed rebuilds it in both
#   t_ps_tracked_cache_and_links   a branch that tracks a forged .sumela/.wiki/team-cache.tsv and a
#                                  dangling .sumela/.wiki/.gitignore link: neither twin reads the one
#                                  nor writes through the other
#   t_ps_writes_run_through_bash   team key (--detect, --write, --confirm) and team focus (a text,
#                                  --clear) from PowerShell land, through Git Bash
#   t_ps_scale_show                500 records x 20 pushed refs, the base cached: both twins agree,
#                                  timed (SKIP_SCALE=1 skips)
#   t_ps_scale_wsf_build           R1-21's scale fixture (tests/lib/wiki-scale-fixture.sh): both
#                                  twins agree; the CLI timed in both shells (cold, cached), git
#                                  spawns counted, and the library entry (Get-WikiTeamText with the
#                                  caller's for-each-ref, worktree list and paths) timed in process:
#                                  the first call in a process is what a digest pays (measured
#                                  0.6-0.9 s; the best of 3 processes asserted within 1.5 s), a
#                                  second one about 0.4 s (reported) (SKIP_SCALE=1 skips)
#   t_ps_own_task_binds_as_task_show
#                                  own tasks across worktrees (R2-P3b, a clock ahead R2-P3) and
#                                  tiers: both twins agree, and PowerShell's team show --mine
#                                  reports the state and copy its task show binds; a renamed
#                                  branch's orphan cleared
#   t_ps_stat_cache_either_flavor  bash under a GNU stat and a BSD stat (shims): PowerShell reads
#                                  the cache either wrote and rewrites nothing
#   t_ps_clear_leaves_what_a_base_holds, t_ps_key_write_claims
#                                  --clear from PowerShell leaves a file a base holds (a branch
#                                  pruned here but alive in another clone, whose later merge stays
#                                  clean; a branch never fetched in a narrow clone); team key
#                                  --write claims a key nothing holds, so the developer's own merged
#                                  records do not bring the guide
# The repositories come from a bash builder run with bash (Git Bash on Windows, Get-GitBash); the
# records and focus files are written by hand and by the bash twin. Without bash the suite SKIPs.
#
# Run:  pwsh -NoProfile -File tests/test_wiki_team.ps1   (or: powershell -NoProfile -File ...)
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
. (Join-Path $PSScriptRoot 'lib/wiki-twin-diff.ps1')
$utf8 = New-Object System.Text.UTF8Encoding $false
$onWindows = ([Environment]::OSVersion.Platform -eq [PlatformID]::Win32NT)
# the time limits: as written on a developer's machine, twice that on a shared CI runner, two and a half
# times on Windows (Windows PowerShell 5.1 is the slowest host; R1-32 measured it there)
$timeFactor = 1.0; if ($env:CI) { $timeFactor = 2.0 }; if ($onWindows) { $timeFactor = 2.5 }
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
    Write-Host "  SKIP  no bash ($($script:WikiGitBashWhy)): the team twins are not compared"
    Write-Host ''
    Write-Host 'test_wiki_team.ps1: 0 passed, 0 failed (skipped)'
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
        Ok "$label (exit $($s.Code), $($utf8.GetByteCount($s.Out)) B)"
    } else {
        Bad ($label + (Format-TwinDiff $s $p))
    }
    return $s
}

$work = Join-Path ([IO.Path]::GetTempPath()) ('wiki-team-ps-' + [guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($work)
$work = Resolve-WikiPhysical ((Resolve-Path -LiteralPath $work).ProviderPath)
$w = P $work
$savedEnv = @{}
$envNames = @('XDG_STATE_HOME', 'LOCALAPPDATA', 'GIT_DIR', 'GIT_WORK_TREE', 'WIKI_PATH', 'SUMELA_SUMMARIES_DIR', 'GIT_CONFIG_NOSYSTEM', 'GIT_CONFIG_GLOBAL', 'WF_GITCONFIG', 'TMPDIR', 'TMP', 'TEMP', 'GIT_AUTHOR_EMAIL')
foreach ($n in $envNames) { $savedEnv[$n] = [Environment]::GetEnvironmentVariable($n) }
try {
    foreach ($n in @('GIT_DIR', 'GIT_WORK_TREE', 'WIKI_PATH', 'SUMELA_SUMMARIES_DIR', 'GIT_AUTHOR_EMAIL')) { [Environment]::SetEnvironmentVariable($n, [NullString]::Value) }
    $workTmp = Join-Path $work 'tmp'
    [void][IO.Directory]::CreateDirectory($workTmp)
    foreach ($n in @('TMPDIR', 'TMP', 'TEMP')) { [Environment]::SetEnvironmentVariable($n, $workTmp) }
    $env:GIT_CONFIG_NOSYSTEM = '1'
    $gitconfig = Join-Path $work 'gitconfig'
    $gitEmpty = Join-Path $work 'git-empty'
    Write-Text $gitconfig ''; Write-Text $gitEmpty ''
    [void](tgit config --file $gitconfig core.attributesFile $gitEmpty)
    [void](tgit config --file $gitconfig core.excludesFile $gitEmpty)
    $env:GIT_CONFIG_GLOBAL = $gitconfig
    $env:WF_GITCONFIG = $gitconfig
    if ($onWindows) { $env:LOCALAPPDATA = Join-Path $work 'localappdata'; [void][IO.Directory]::CreateDirectory($env:LOCALAPPDATA) }
    else { $env:XDG_STATE_HOME = Join-Path $work 'state' }

    $ci = [Globalization.CultureInfo]::CurrentCulture.Name
    $r = Invoke-Child $hostExe @('-NoProfile', '-Command', '[Globalization.CultureInfo]::CurrentCulture.Name') $work $null
    Write-Host ("  note  culture: this suite " + $ci + ", a child pwsh " + $r.Out.Trim())

    # The repositories, from one bash run.
    $b = @'
W="__W__"; TOOL="__TOOL__"
D="$(printf '\302\267')"; MD="$(printf '\342\200\224')"
NOWS="$(date +%s)"
iso() { LC_ALL=C awk -v e="$1" 'BEGIN { d = int(e / 86400); r = e - d * 86400; z = d + 719468; era = int(z / 146097); doe = z - era * 146097
  yoe = int((doe - int(doe / 1460) + int(doe / 36524) - int(doe / 146096)) / 365); y = yoe + era * 400; doy = doe - (365 * yoe + int(yoe / 4) - int(yoe / 100))
  mp = int((5 * doy + 2) / 153); dd = doy - int((153 * mp + 2) / 5) + 1; mm = (mp < 10) ? mp + 3 : mp - 9; if (mm <= 2) y++
  printf "%04d-%02d-%02dT%02d:%02d:%02dZ\n", y, mm, dd, int(r / 3600), int((r % 3600) / 60), r % 60 }'; }
ago() { iso $((NOWS - $1 * 86400)); }
WK=docs/second-brain/wiki; TS="$WK/_tasks"; TM="$WK/_team"
T() { local d="$1"; shift; bash "$TOOL" -C "$d" "$@" > /dev/null || { echo "$* failed in $d" >&2; exit 1; }; }
rec() {
  local f="$1" k="$2" o="$3" s="$4" c="$5" b="${6:-}" st="${7:-}" nx="${8:-}" ti="${9:-Task $2}"
  mkdir -p "$(dirname "$f")"
  { printf -- '---\ntype: task\ntask: %s\ntitle: %s\nowner: Some One\nowner_key: %s\nstatus: %s\ncreated: %s\nspec: -\nplan: -\n---\n\n# Task %s %s\n\n## Task Ground Rules\n\n## Task Decisions\n\n## Open Questions\n\n## Agent Notes\n\n## Continue Point\n' "$k" "$ti" "$o" "$s" "$c" "$MD" "$ti"
    [ -z "$b" ] || printf '\n### %s\n- %s %s %s %s checkpoint: -\n' "$b" "$st" "$D" "$nx" "$D"
    printf '\n## Sessions\n\n## Close-out\n'; } > "$f"
}
focusf() { mkdir -p "$(dirname "$1")"; printf -- '---\ntype: team-member\ndeveloper_key: %s\nbranch: %s\n---\n\n## Focus\n- %s\nupdated: %s\n' "$2" "$3" "$5" "$4" > "$1"; }
mkdev() { local m="$1/$2"; git clone -q "$1/origin.git" "$m" && git -C "$m" config user.name "$2" && git -C "$m" config user.email "$3" &&
  git -C "$m" config commit.gpgsign false && mkdir -p "$m/.git/fx-no-hooks" && git -C "$m" config core.hooksPath "$m/.git/fx-no-hooks" &&
  { [ -z "$4" ] || git -C "$m" config sumela.devKey "$4"; }; }
cp1() { git -C "$1" add -A && git -C "$1" commit -qm "$2" && git -C "$1" push -q -u origin HEAD 2> /dev/null; }
fetchat() { git -C "$1" fetch -q origin && TZ=UTC touch -t 202601020304.05 "$(git -C "$1" rev-parse --path-format=absolute --git-common-dir)/FETCH_HEAD"; }
F="$W/fx"; S="$F/seed"
mkdir -p "$F" && git init -q --bare -b main "$F/origin.git" && git init -q -b main "$S" && git -C "$S" config user.name Seed && git -C "$S" config user.email seed@example.com || exit 1
mkdir -p "$S/.sumela" "$S/$WK" "$S/src" && printf '0.20.1\n' > "$S/.sumela/VERSION" && printf '.sumela/.wiki/\n' > "$S/.gitignore" && printf 'one\n' > "$S/src/a.txt"
rec "$S/$TS/2026-01-01-b-fresh.md" 2026-01-01-b-fresh dev-b active "$(ago 2)" task/b0 "$(ago 2)" "$(printf 'fresh next \303\226nbellek \304\260\303\247erik')"
rec "$S/$TS/2026-01-01-b-stale.md" 2026-01-01-b-stale dev-b paused "$(ago 20)"
rec "$S/$TS/2026-01-01-b-gone.md" 2026-01-01-b-gone dev-b active "$(ago 40)"
rec "$S/$TS/2026-01-01-a-old.md" 2026-01-01-a-old dev-a paused "$(ago 90)"
rec "$S/$TS/2026-01-01-closed.md" 2026-01-01-closed dev-b done "$(ago 5)" task/cl "$(ago 5)" "old next"
printf -- '- %s %s done %s promoted: - %s retired: - %s carried: -\n' "$(ago 1)" "$D" "$D" "$D" "$D" >> "$S/$TS/2026-01-01-closed.md"
rec "$S/$TS/2026-01-01-tab.md" 2026-01-01-tab "$(printf 'dev-b\tx')" active "$(ago 1)"
focusf "$S/$TM/dev-b/old-00000000.md" dev-b task/old "$(ago 20)" "$(printf 'b focus \342\200\256 rtl password=hunter22')"
focusf "$S/$TM/dev-c/old-00000000.md" dev-c task/old "$(ago 40)" "c's old focus"
focusf "$S/$TM/dev-a/old-00000000.md" dev-a task/old "$(ago 90)" "a's old focus"
focusf "$S/$TM/dev-z/x-00000000.md" dev-y "$(printf 'task/\342\200\250x')" "$(ago 1)" "not z"
git -C "$S" add -A && git -C "$S" commit -qm init && git -C "$S" remote add origin "$F/origin.git" && git -C "$S" push -q origin main || exit 1
mkdev "$F" a dev-a@example.com dev-a && mkdev "$F" b dev-b@example.com dev-b && mkdev "$F" c dev-c@example.com "" || exit 1
B="$F/b"
git -C "$B" checkout -q -b task/old origin/main
rec "$B/$TS/2026-01-01-closed.md" 2026-01-01-closed dev-b active "$(ago 5)" task/cl "$(ago 5)" "old next"
cp1 "$B" "an older copy, still active"
git -C "$B" checkout -q -b task/b1 origin/main
T "$B" team key --write dev-b --confirm
T "$B" task new "B one $(printf '\303\266l\303\247\303\274m')" --key 2026-02-01-b-one
T "$B" task continue "b's next step"
T "$B" team focus "b on the exporter" "and the importer"
printf 'b\n' >> "$B/src/a.txt"; printf 'b\n' > "$B/src/b.txt"
cp1 "$B" "b one"
git -C "$B" checkout -q -b task/evil origin/main
rec "$B/$TS/2026-02-02-evil.md" 2026-02-02-evil dev-b active "$(ago 1)" "$(printf 'task/x\342\200\256gnp')" "$(ago 1)" "$(printf 'next \342\200\250  2026-01-01-forged %s active\tcol \302\205 token: ghp_abc123 AKIAABCDEFGHIJKLMNOP' "$D")" "$(printf 'Title \342\200\256 \342\200\213 \302\205 \033[31m')"
rec "$B/$TS/2026-02-02-badbytes.md" 2026-02-02-badbytes dev-b active "$(ago 1)" task/evil "$(ago 1)" "$(printf 'bytes \377 and \342\200 cut and \360\237\230\200 emoji')"
cp1 "$B" "evil"
git -C "$B" checkout -q -b task/near origin/main
rec "$B/$TS/2026-02-03-future.md" 2026-02-03-future dev-b paused "$(ago 2)" task/near "$(iso $((NOWS + 7200)))" "near future"
cp1 "$B" "near"
git -C "$B" checkout -q -b task/real origin/main
rec "$B/$TS/2026-02-03-future.md" 2026-02-03-future dev-b active "$(ago 2)" task/real "$(iso $((NOWS + 3600)))" "real, ahead too"
cp1 "$B" "real"
git -C "$B" checkout -q -b task/far origin/main
rec "$B/$TS/2026-02-03-future.md" 2026-02-03-future dev-b done "$(ago 2)" task/far "2099-01-01T00:00:00Z" "far"
cp1 "$B" "far"
git -C "$B" checkout -q -b task/reopen origin/main
rec "$B/$TS/2026-01-01-closed.md" 2026-01-01-closed dev-b active "$(ago 5)" task/cl "$(ago 5)" "reopened next"
printf -- '- %s %s done %s promoted: - %s retired: - %s carried: -\n- %s %s reopened %s promoted: - %s retired: - %s carried: -\n' "$(ago 1)" "$D" "$D" "$D" "$D" "$(iso $((NOWS - 3600)))" "$D" "$D" "$D" "$D" >> "$B/$TS/2026-01-01-closed.md"
cp1 "$B" "reopen"
A="$F/a"
fetchat "$A"; fetchat "$F/c"; fetchat "$B"
git -C "$A" worktree add -q -b task/a1 "$F/a1" origin/main
T "$F/a1" task new "A one" --key 2026-03-01-a-one
T "$F/a1" task continue "a's next step"
printf 'a\n' >> "$F/a1/src/a.txt"
git -C "$F/a1" add -A && git -C "$F/a1" commit -qm "a one"
T "$F/a1" task set --status paused
T "$A" team focus "pending from the base checkout"
git -C "$A" checkout -q -b task/local origin/main
rec "$A/$TS/2026-03-02-local.md" 2026-03-02-local dev-a active "$(ago 1)"
git -C "$A" add -A && git -C "$A" commit -qm local && git -C "$A" checkout -q main
git -C "$A" worktree add -q -b task/a2 "$F/a2" origin/main
rec "$F/a2/$TS/2026-03-03-untracked.md" 2026-03-03-untracked dev-a active "$(ago 1)"
mkdir -p "$W/nogit/.sumela"
NB="$W/nobase"; git init -q -b trunk "$NB" && mkdir -p "$NB/.sumela" "$NB/$WK" && printf '0.20.1\n' > "$NB/.sumela/VERSION" &&
  git -C "$NB" -c user.name=n -c user.email=n@example.com commit -q --allow-empty -m x || exit 1
# a branch that tracks a forged cache and a dangling .gitignore link under .sumela/.wiki/
git -C "$B" checkout -q -b review-me origin/main && mkdir -p "$B/.sumela/.wiki" &&
  printf 'sumela-wiki team cache\t2\t0.20.1\tdocs/second-brain/wiki\trefs/remotes/origin/main=%s\t1\nF\tbase\trefs/remotes/origin/main\tdev-q/x\t0000000000000000000000000000000000000001\t0\t2\tdev-q\tx\t%s\tTRACKED CACHE ROW\t\t-\n' "$(git -C "$B" rev-parse 'origin/main^{tree}')" "$(ago 0)" > "$B/.sumela/.wiki/team-cache.tsv" &&
  { ln -s "$W/outside/planted" "$B/.sumela/.wiki/.gitignore" 2> /dev/null || :; } &&      # Git Bash makes no dangling link: the cache alone
  git -C "$B" add -f .sumela/.wiki && git -C "$B" commit -qm notes && git -C "$B" push -q origin review-me 2> /dev/null || exit 1
mkdir -p "$W/outside"
fetchat "$A" && git -C "$A" worktree add -q --detach "$F/rv" origin/review-me || exit 1
# combining marks right after a colon: focus files (this module's parse) and records (R1-19's)
CMK="$(printf '\314\201')"
for o in cm cr; do
  G="$W/$o"; mkdir -p "$G" && git init -q --bare -b main "$G/origin.git" && git init -q -b main "$G/seed" && git -C "$G/seed" config user.name s && git -C "$G/seed" config user.email s@example.com &&
    mkdir -p "$G/seed/.sumela" "$G/seed/$WK" && printf '0.20.1\n' > "$G/seed/.sumela/VERSION" && printf '# Log\n' > "$G/seed/$WK/_LOG.md" &&
    git -C "$G/seed" add -A && git -C "$G/seed" commit -qm init && git -C "$G/seed" remote add origin "$G/origin.git" && git -C "$G/seed" push -q origin main &&
    mkdev "$G" a dev-a@example.com dev-a && mkdev "$G" c dev-c@example.com dev-c || exit 1
done
G="$W/cm/c"; git -C "$G" checkout -q -b task/c1 origin/main
focusf "$G/$TM/dev-c/c1-00000000.md" "$CMK dev-c" task/c1 "$(ago 1)" "a mark after developer_key's colon"
focusf "$G/$TM/dev-c/c2-00000000.md" dev-c "$CMK x" "$(ago 0)" "a mark after branch's colon"
cp1 "$G" "marks" && fetchat "$W/cm/a" || exit 1
G="$W/cr/c"; git -C "$G" checkout -q -b task/k1 origin/main
rec "$G/$TS/2026-03-09-comb.md" 2026-03-09-comb dev-c active "$(ago 1)" task/k1 "$(ago 1)" "comb next"
sed "s/^status: active/status:$CMK paused/" "$G/$TS/2026-03-09-comb.md" > "$G/x.tmp" && mv "$G/x.tmp" "$G/$TS/2026-03-09-comb.md"
rec "$G/$TS/2026-03-10-two.md" 2026-03-10-two dev-c active "$(ago 3)" task/k1 "$(ago 2)" "older next on k1"
cp1 "$G" k1 || exit 1
git -C "$G" checkout -q -b task/k2 origin/main
rec "$G/$TS/2026-03-10-two.md" 2026-03-10-two dev-c active "$(ago 3)" task/k2 "$(ago 1)" "newer next on k2"
awk -v m="$CMK" '/^created: / && !d { print "created:" m " x"; d = 1 } { print }' "$G/$TS/2026-03-10-two.md" > "$G/x.tmp" && mv "$G/x.tmp" "$G/$TS/2026-03-10-two.md"
cp1 "$G" k2 && fetchat "$W/cr/a" || exit 1
'@
    $b = $b.Replace('__W__', $w).Replace('__TOOL__', (P $toolSh))
    $r = Invoke-BashText $b
    if ($r.Code -ne 0) { Bad ('building the repositories: ' + $r.Out + $r.Err); throw 'no fixtures' }
    Ok 'the repositories (records written by hand and by the bash twin)'
    $A = Join-Path $work 'fx/a'; $A1 = Join-Path $work 'fx/a1'; $Bc = Join-Path $work 'fx/b'; $C = Join-Path $work 'fx/c'

    # ------------------------------------------------------------------------------------------
    Write-Host '== t_ps_show_equals_bash_show'
    foreach ($d in @($A, $A1, $Bc, $C)) {
        foreach ($fl in @(@(), @('--all'), @('--mine'), @('--section'), @('--all', '--section'))) {
            [void](Compare-Twins ('show ' + ($fl -join ' ') + ' @ ' + $d.Substring($work.Length)) (@('-C', $d, 'team', 'show') + $fl))
        }
    }
    $s = Invoke-Sh @('-C', $A1, 'team', 'show')
    Has '...the task branch shows an overlap flag' $s.Out 'overlap: src/a.txt'
    Has '...my uncommitted pause binds (this checkout)' $s.Out ('2026-03-01-a-one ' + [char]0xB7 + ' paused')
    Has '...the pending focus' $s.Out 'pending (team focus --flush on a task branch writes it)'
    Has '...hostile text sanitized' $s.Out 'token: [redacted]'
    Has '...the malformed record named' $s.Err 'the record 2026-01-01-tab on origin/main has a tab'
    foreach ($x in @(@('show', '--bogus'), @('show', '--mine', '--section'), @('show', '--all', '--all'), @('show', 'x'), @('nope'), @())) {
        [void](Compare-Twins ('usage: team ' + ($x -join ' ')) (@('-C', $A, 'team') + $x))
    }
    [void](Compare-Twins 'no base' @('-C', (Join-Path $work 'nobase'), 'team', 'show'))
    [void](Compare-Twins 'not a git work tree' @('-C', (Join-Path $work 'nogit'), 'team', 'show'))

    # ------------------------------------------------------------------------------------------
    Write-Host '== t_ps_combining_marks'
    [void](Compare-Twins 'focus files with U+0301 after the colon of developer_key: and branch:' @('-C', (Join-Path $work 'cm/a'), 'team', 'show'))
    $s = Invoke-Sh @('-C', (Join-Path $work 'cm/a'), 'team', 'show')
    Has '...the one whose developer_key starts with the mark is nobody''s focus' $s.Err 'names developer_key '
    Has '...the other shows, its branch as recorded' $s.Out 'a mark after branch''s colon'
    [void](Compare-Twins 'records with U+0301 after status:, and a repeated created: whose first has it' @('-C', (Join-Path $work 'cr/a'), 'team', 'show'))

    # ------------------------------------------------------------------------------------------
    Write-Host '== t_ps_cache_shared'
    $gp = tgit -C $A1 rev-parse --path-format=absolute --git-path sumela-wiki
    $cache = Join-Path $gp 'team-cache.tsv'
    $stat = Join-Path $gp 'team-stat.tsv'
    Same 'the caches live in the worktree''s git directory, not in .sumela/.wiki' $false ([IO.File]::Exists((Join-Path $A1 '.sumela/.wiki/team-cache.tsv')))
    # cold: the main worktree's caches too, a new worktree starts from them (test_wiki_digest)
    $common = Join-Path (tgit -C $A1 rev-parse --path-format=absolute --git-common-dir) 'sumela-wiki'
    foreach ($f in @($cache, $stat, (Join-Path $common 'team-cache.tsv'), (Join-Path $common 'team-stat.tsv'))) { if ([IO.File]::Exists($f)) { [IO.File]::Delete($f) } }
    $old = New-Object DateTime 2020, 1, 1, 0, 0, 0, ([DateTimeKind]::Utc)
    $years = { '' + [IO.File]::GetLastWriteTimeUtc($cache).Year + ' ' + [IO.File]::GetLastWriteTimeUtc($stat).Year }
    $p = Invoke-Ps @('-C', $A1, 'team', 'show')
    Same 'PowerShell writes both caches: exit 0' '0 True True' ('' + $p.Code + ' ' + [IO.File]::Exists($cache) + ' ' + [IO.File]::Exists($stat))
    Has '...its stat cache names no stat flavor' ([IO.File]::ReadAllLines($stat)[0]) ([string][char]9 + '-' + [char]9)
    $pc = [IO.File]::ReadAllBytes($cache)
    foreach ($f in @($cache, $stat)) { [IO.File]::SetLastWriteTimeUtc($f, $old) }
    $s = Invoke-Sh @('-C', $A1, 'team', 'show')
    Same 'bash reads the caches PowerShell wrote: the same view' ($p.Out + $p.Err) ($s.Out + $s.Err)
    Same '...and rewrites neither (both valid, no file changed)' '2020 2020' (& $years)
    foreach ($f in @($cache, $stat)) { [IO.File]::Delete($f) }
    $s = Invoke-Sh @('-C', $A1, 'team', 'show')
    Same 'bash writes the base cache with the same bytes' ([Convert]::ToBase64String($pc)) ([Convert]::ToBase64String([IO.File]::ReadAllBytes($cache)))
    foreach ($f in @($cache, $stat)) { [IO.File]::SetLastWriteTimeUtc($f, $old) }
    $p2 = Invoke-Ps @('-C', $A1, 'team', 'show')
    Same 'PowerShell reads the caches bash wrote: the same view' ($s.Out + $s.Err) ($p2.Out + $p2.Err)
    Same '...and rewrites neither' '2020 2020' (& $years)
    $sd = Join-Path $gp 'state-dir'
    Same '...the state directory is remembered' $true ([IO.File]::Exists($sd))
    $p3 = Invoke-Ps @('-C', $A1, 'team', 'show')
    [IO.File]::SetLastWriteTimeUtc($sd, $old)
    $p3 = Invoke-Ps @('-C', $A1, 'team', 'show')
    Same '...and read back by PowerShell, not looked up again' 2020 ([IO.File]::GetLastWriteTimeUtc($sd).Year)
    Write-Text (Join-Path $A1 'docs/second-brain/wiki/_tasks/2026-03-01-a-one.md') ([IO.File]::ReadAllText((Join-Path $A1 'docs/second-brain/wiki/_tasks/2026-03-01-a-one.md'), $utf8).Replace('status: paused', 'status: active'))
    [void](Compare-Twins 'a worktree file changed: both see it through the stat cache' @('-C', $A1, 'team', 'show', '--mine'))
    $r = Invoke-BashText ('cd "' + (P (Join-Path $work 'fx/seed')) + '" && printf "x\n" > src/x.txt && git add -A && git commit -qm x && git push -q origin main && git -C "' + (P $A) + '" fetch -q origin && TZ=UTC touch -t 202601020304.05 "' + (P $A) + '/.git/FETCH_HEAD"')
    Same '(a new base commit)' 0 $r.Code
    [void](Compare-Twins 'a base whose tree changed: both rebuild' @('-C', $A1, 'team', 'show'))
    [IO.File]::AppendAllText($cache, 'T' + [char]9 + 'damaged' + $LF)
    [void](Compare-Twins 'a damaged cache: both rebuild' @('-C', $A1, 'team', 'show', '--section'))
    $ls = [IO.File]::ReadAllLines($cache)
    [IO.File]::WriteAllText($cache, ($ls[0] + $LF + $ls[1] + $LF), $utf8)
    [void](Compare-Twins 'a truncated cache (the row count disagrees): both rebuild' @('-C', $A1, 'team', 'show'))

    # ------------------------------------------------------------------------------------------
    Write-Host '== t_ps_own_task_binds_as_task_show'
    $b4 = @'
W="__W__"; TOOL="__TOOL__"
D="$(printf '\302\267')"; NOWS="$(date +%s)"
iso() { LC_ALL=C awk -v e="$1" 'BEGIN { d = int(e / 86400); r = e - d * 86400; z = d + 719468; era = int(z / 146097); doe = z - era * 146097
  yoe = int((doe - int(doe / 1460) + int(doe / 36524) - int(doe / 146096)) / 365); y = yoe + era * 400; doy = doe - (365 * yoe + int(yoe / 4) - int(yoe / 100))
  mp = int((5 * doy + 2) / 153); dd = doy - int((153 * mp + 2) / 5) + 1; mm = (mp < 10) ? mp + 3 : mp - 9; if (mm <= 2) y++
  printf "%04d-%02d-%02dT%02d:%02d:%02dZ\n", y, mm, dd, int(r / 3600), int((r % 3600) / 60), r % 60 }'; }
WK=docs/second-brain/wiki; TS="$WK/_tasks"; TM="$WK/_team"
T() { local d="$1"; shift; bash "$TOOL" -C "$d" "$@" > /dev/null || { echo "$* failed in $d" >&2; exit 1; }; }
G="$W/own"; mkdir -p "$G" && git init -q --bare -b main "$G/origin.git" && git init -q -b main "$G/seed" && git -C "$G/seed" config user.name s && git -C "$G/seed" config user.email s@example.com &&
  mkdir -p "$G/seed/.sumela" "$G/seed/$WK" && printf '0.20.1\n' > "$G/seed/.sumela/VERSION" && printf '# Log\n' > "$G/seed/$WK/_LOG.md" &&
  git -C "$G/seed" add -A && git -C "$G/seed" commit -qm init && git -C "$G/seed" remote add origin "$G/origin.git" && git -C "$G/seed" push -q origin main || exit 1
A="$G/a"; git clone -q "$G/origin.git" "$A" && git -C "$A" config user.name a && git -C "$A" config user.email dev-a@example.com && git -C "$A" config sumela.devKey dev-a || exit 1
INIT="$(git -C "$A" rev-parse HEAD)"
cp1() { git -C "$1" add -A && git -C "$1" commit -qm "$2" && git -C "$1" push -q -u origin HEAD 2> /dev/null; }
# R2-P3b: the same clock; a stampless pause on a3 last
git -C "$A" worktree add -q -b task/a3 "$G/a3" origin/main
T "$G/a3" task new "Two halves" --key 2026-07-02-two; cp1 "$G/a3" rec || exit 1
git -C "$A" worktree add -q -b task/a4 "$G/a4" task/a3
T "$G/a3" task continue "first half on a3"; sleep 2
T "$G/a4" task continue --task 2026-07-02-two "second half on a4"; sleep 2
T "$G/a3" task set --status paused --task 2026-07-02-two
# R2-P3: b4's clock ahead, then a stampless pause on b4
git -C "$A" worktree add -q -b task/b3 "$G/b3" origin/main
T "$G/b3" task new "Skewed" --key 2026-07-01-two; cp1 "$G/b3" rec || exit 1
git -C "$A" worktree add -q -b task/b4 "$G/b4" task/b3
T "$G/b3" task continue "first half on b3"; sleep 1
T "$G/b4" task continue --task 2026-07-01-two "second half on b4"
F4="$G/b4/$TS/2026-07-01-two.md"
LC_ALL=C awk -v ah="$(iso $((NOWS + 600)))" '/^### task\/b4/ { b = 1; print; next } b && /^- [0-9]/ { sub(/^- [^ ]+/, "- " ah); b = 0 } { print }' "$F4" > "$G/x" && cat "$G/x" > "$F4"
sleep 2; T "$G/b4" task set --status paused --task 2026-07-01-two
# tier: a base's copy before an unmerged branch's newer one, from a checkout without a copy
git -C "$A" worktree add -q -b task/x "$G/x1" origin/main
T "$G/x1" task new "Tiers" --key 2026-07-04-tier; T "$G/x1" task continue "the base's next"; cp1 "$G/x1" rec && git -C "$G/x1" push -q origin HEAD:main || exit 1
sleep 1; T "$G/x1" task continue "the branch's newer next"; cp1 "$G/x1" newer || exit 1
git -C "$G/x1" checkout -q --detach && git -C "$A" worktree remove --force "$G/x1"
git -C "$A" worktree add -q -b task/view "$G/view" "$INIT"
# a tie between two refs on date and committer time: the smaller full refname
MD="$(printf '\342\200\224')"
for b in zeta alpha; do
  git -C "$A" worktree add -q -b "task/$b" "$G/t-$b" "$INIT" && mkdir -p "$G/t-$b/$TS" &&
    printf -- '---\ntype: task\ntask: 2026-07-05-tie\ntitle: Tie\nowner: Some One\nowner_key: dev-a\nstatus: active\ncreated: %s\nspec: -\nplan: -\n---\n\n# Task %s Tie\n\n## Task Ground Rules\n\n## Task Decisions\n\n## Open Questions\n\n## Agent Notes\n\n## Continue Point\n\n### task/%s\n- %sT00:00:01Z %s next on %s %s checkpoint: -\n\n## Sessions\n\n## Close-out\n' \
      "$(iso $((NOWS - 86400)))" "$MD" "$b" "$(date -u +%Y-%m-%d)" "$D" "$b" "$D" > "$G/t-$b/$TS/2026-07-05-tie.md" &&
    git -C "$G/t-$b" add -A && GIT_COMMITTER_DATE="@$((NOWS - 60)) +0000" git -C "$G/t-$b" commit -qm "$b" && git -C "$G/t-$b" push -q -u origin "task/$b" 2> /dev/null || exit 1
  git -C "$A" worktree remove --force "$G/t-$b" && git -C "$A" branch -q -D "task/$b" || exit 1
done
# tier 4: a local branch's copy before a newer one on a pushed ref only
git -C "$A" worktree add -q -b task/loc "$G/loc" "$INIT"; T "$G/loc" task new "Mine" --key 2026-07-06-mine; T "$G/loc" task continue "next on my branch"
LC_ALL=C sed "s/$(date -u +%Y-%m-%d)/$(iso $((NOWS - 259200)) | cut -c1-10)/g" "$G/loc/$TS/2026-07-06-mine.md" > "$G/x" && cat "$G/x" > "$G/loc/$TS/2026-07-06-mine.md"; git -C "$G/loc" add -A && git -C "$G/loc" commit -qm loc
git -C "$G/loc" checkout -q -b task/psh; T "$G/loc" task continue "next pushed by someone"; cp1 "$G/loc" psh || exit 1
git -C "$G/loc" checkout -q task/loc; echo x > "$G/loc/x"; git -C "$G/loc" add -A; printf '\n' >> "$G/loc/$TS/2026-07-06-mine.md"; git -C "$G/loc" add -A; git -C "$G/loc" commit -qm more
git -C "$A" worktree remove --force "$G/loc"; git -C "$A" branch -q -D task/psh
git -C "$A" fetch -q origin && TZ=UTC touch -t 202601020304.05 "$A/.git/FETCH_HEAD"
# a renamed branch's orphan, cleared
git -C "$A" worktree add -q -b task/old "$G/ren" origin/main
T "$G/ren" team key --write dev-a --confirm
T "$G/ren" team focus "on the old name"; git -C "$G/ren" add -A && git -C "$G/ren" commit -qm f1
git -C "$G/ren" branch -m task/old task/new
T "$G/ren" team focus "on the new name"; git -C "$G/ren" add -A && git -C "$G/ren" commit -qm f2
H="$(printf 'sumela-branch:task/a3' | { command -v sha256sum > /dev/null 2>&1 && sha256sum || shasum -a 256; } | cut -c1-8)"
printf -- '---\ntype: team-member\ndeveloper_key: dev-a\nbranch: task/a3\n---\n\n## Focus\n- kept: its branch exists\nupdated: %s\n' "$(iso $NOWS)" > "$G/ren/$TM/dev-a/task-a3-$H.md"
'@
    $r = Invoke-BashText ($b4.Replace('__W__', $w).Replace('__TOOL__', (P $toolSh)))
    if ($r.Code -ne 0) { Bad ('building the own-task fixture: ' + $r.Out + $r.Err) }
    else {
        $oa = Join-Path $work 'own/a'; $ov = Join-Path $work 'own/view'
        [void](Compare-Twins 'own tasks across worktrees and tiers: show --mine from the main checkout' @('-C', $oa, 'team', 'show', '--mine'))
        [void](Compare-Twins '...and from a checkout without a copy' @('-C', $ov, 'team', 'show', '--mine'))
        $rn = Join-Path $work 'own/ren'
        $p = Invoke-Ps @('-C', $rn, 'team', 'focus', '--clear')
        Same 'team focus --clear from PowerShell after a rename: exit 0' 0 $p.Code
        Has '...the old name''s file removed too' $p.Out 'removed too: its branch task/old is no local or remote-tracking branch any more'
        $kept = @([IO.Directory]::GetFiles((Join-Path $rn 'docs/second-brain/wiki/_team/dev-a')) | ForEach-Object { [IO.Path]::GetFileName($_) })
        Same '...only the existing branch''s file is left' 'task-a3-' ([string]::Join(' ', $kept).Substring(0, [Math]::Min(8, [string]::Join(' ', $kept).Length)))
        Same '...one file' 1 $kept.Count
        [void](Compare-Twins 'a renamed branch''s orphan cleared: show --mine' @('-C', $rn, 'team', 'show', '--mine'))
        $cases = @(@($oa, '2026-07-02-two', 'R2-P3b, the same clock', 'first half on a3'), @($oa, '2026-07-01-two', 'R2-P3, a clock ahead (its own line ahead, capped at now)', 'second half on b4'), @($ov, '2026-07-04-tier', 'a base before an unmerged branch', 'the base''s next'), @($ov, '2026-07-06-mine', 'a local branch before a newer pushed ref', 'next on my branch'), @($ov, '2026-07-05-tie', 'two refs tied on date and committer time (the smaller refname)', 'next on alpha'))
        foreach ($cs in $cases) {
            $t = Invoke-Ps @('-C', $cs[0], 'task', 'show', '--task', $cs[1])
            $m = Invoke-Ps @('-C', $cs[0], 'team', 'show', '--mine')
            $tl = ''; foreach ($l in $t.Out.Split([char]10)) { if ($l.StartsWith('task ' + $cs[1] + ' ', [StringComparison]::Ordinal)) { $tl = $l; break } }
            $ml = ''; foreach ($l in $m.Out.Split([char]10)) { if ($l.StartsWith('  ' + $cs[1] + ' ', [StringComparison]::Ordinal)) { $ml = $l; break } }
            $sep = ' ' + [char]0xB7 + ' '
            $ts = ''; $p = $tl.Split(@($sep), [StringSplitOptions]::None); if ($p.Length -ge 2) { $ts = $p[1] }
            $ms = ''; $p = $ml.Split(@($sep), [StringSplitOptions]::None); if ($p.Length -ge 2) { $ms = $p[1] }
            Same ($cs[2] + ': PowerShell''s team show --mine reports its task show''s state') $ts $ms
            $i = $ml.IndexOf(' next: ', [StringComparison]::Ordinal); $nx = ''
            if ($i -ge 0) { $nx = $ml.Substring($i + 7); $j = $nx.LastIndexOf(' (', [StringComparison]::Ordinal); if ($j -ge 0) { $nx = $nx.Substring(0, $j) } }
            if ($nx.Length -gt 0) { Has ($cs[2] + ': ...its next step is the bound copy''s') $t.Out ($sep + $nx + $sep) } else { Bad ($cs[2] + ': ...a next step (' + $ml + ')') }
            if ($cs[3]) { Same ($cs[2] + ': ...the copy expected') $cs[3] $nx }
        }
    }

    # ------------------------------------------------------------------------------------------
    Write-Host '== t_ps_clear_leaves_what_a_base_holds and t_ps_key_write_claims'
    $b6 = @'
W="__W__"; TOOL="__TOOL__"
WK=docs/second-brain/wiki
mkorg() { local G="$1"; mkdir -p "$G" && git init -q --bare -b main "$G/origin.git" && git init -q -b main "$G/seed" && git -C "$G/seed" config user.name s && git -C "$G/seed" config user.email s@example.com &&
  mkdir -p "$G/seed/.sumela" "$G/seed/$WK" && printf '0.20.1\n' > "$G/seed/.sumela/VERSION" && printf '# Log\n' > "$G/seed/$WK/_LOG.md" &&
  git -C "$G/seed" add -A && git -C "$G/seed" commit -qm init && git -C "$G/seed" remote add origin "$G/origin.git" && git -C "$G/seed" push -q origin main; }
mkd() { git clone -q "$1/origin.git" "$1/$2" && git -C "$1/$2" config user.name "$2" && git -C "$1/$2" config user.email "$3" && { [ -z "$4" ] || git -C "$1/$2" config sumela.devKey "$4"; }; }
T() { local d="$1"; shift; bash "$TOOL" -C "$d" "$@" > /dev/null || { echo "$* failed in $d" >&2; exit 1; }; }
cp1() { git -C "$1" add -A && git -C "$1" commit -qm "$2" && git -C "$1" push -q -u origin HEAD 2> /dev/null; }
# repro A: task/x alive in clone o; merged into main and its remote ref pruned in clone a
G="$W/r3a"; mkorg "$G" && mkd "$G" o dev-a@example.com dev-a && mkd "$G" a dev-a@example.com dev-a && mkd "$G" h host@example.com "" || exit 1
git -C "$G/a" config sumela.devKeyClaimed dev-a
git -C "$G/o" worktree add -q -b task/x "$G/ox" origin/main; T "$G/ox" team focus "x first"; cp1 "$G/ox" "focus x" || exit 1
git -C "$G/h" fetch -q origin && git -C "$G/h" merge -q --no-ff --no-edit origin/task/x > /dev/null && git -C "$G/h" push -q origin main && git -C "$G/h" push -q origin --delete task/x 2> /dev/null
git -C "$G/a" fetch -q --prune origin && git -C "$G/a" worktree add -q -b task/y "$G/ay" origin/main || exit 1
# repro B: a narrow clone; task/keep alive on origin, never fetched; its file came with main
G="$W/r3b"; mkorg "$G" && mkd "$G" k dev-a@example.com dev-a || exit 1
git -C "$G/k" worktree add -q -b task/keep "$G/kk" origin/main; T "$G/kk" team focus "keep"; cp1 "$G/kk" "focus keep" && git -C "$G/kk" push -q origin HEAD:main || exit 1
git clone -q --single-branch -b main "$G/origin.git" "$G/n" && git -C "$G/n" config user.email dev-a@example.com && git -C "$G/n" config user.name n &&
  git -C "$G/n" config sumela.devKey dev-a && git -C "$G/n" config sumela.devKeyClaimed dev-a && git -C "$G/n" worktree add -q -b task/n1 "$G/n1" origin/main || exit 1
# key --write in a fresh clone
G="$W/kw"; mkorg "$G" && mkd "$G" n new@example.com "" || exit 1
'@
    $r = Invoke-BashText ($b6.Replace('__W__', $w).Replace('__TOOL__', (P $toolSh)))
    if ($r.Code -ne 0) { Bad ('building the round-3 fixtures: ' + $r.Out + $r.Err) }
    else {
        $ay = Join-Path $work 'r3a/ay'
        $xf = @([IO.Directory]::GetFiles((Join-Path $ay 'docs/second-brain/wiki/_team/dev-a')))
        $p = Invoke-Ps @('-C', $ay, 'team', 'focus', '--clear')
        Same 'team focus --clear from PowerShell, task/x''s file from the base (its remote ref pruned): nothing to clear' 0 $p.Code
        Has '...' $p.Out 'team focus --clear: nothing to clear'
        Same '...the file kept' $xf.Count @([IO.Directory]::GetFiles((Join-Path $ay 'docs/second-brain/wiki/_team/dev-a'))).Count
        [void](Compare-Twins '...show after it' @('-C', $ay, 'team', 'show'))
        $r = Invoke-BashText ('G="' + $w + '/r3a"; T() { local d="$1"; shift; bash "' + (P $toolSh) + '" -C "$d" "$@" > /dev/null; }' + $LF +
            'T "$G/ay" team focus "y" && git -C "$G/ay" add -A && git -C "$G/ay" commit -qm y && git -C "$G/ay" push -q -u origin HEAD 2> /dev/null && git -C "$G/h" fetch -q origin && git -C "$G/h" merge -q --no-ff --no-edit origin/task/y > /dev/null && git -C "$G/h" push -q origin main || exit 1' + $LF +
            'sleep 1; T "$G/ox" team focus "x second" && git -C "$G/ox" add -A && git -C "$G/ox" commit -qm x2 && git -C "$G/ox" push -q origin HEAD 2> /dev/null && git -C "$G/h" fetch -q origin || exit 1' + $LF +
            'git -C "$G/h" merge -q --no-ff --no-edit origin/task/x > /dev/null 2>&1')
        Same '...the other clone''s task/x merges after it with no conflict' 0 $r.Code
        $n1 = Join-Path $work 'r3b/n1'
        $p = Invoke-Ps @('-C', $n1, 'team', 'focus', '--clear')
        Same 'team focus --clear from PowerShell in a narrow clone: exit 0' 0 $p.Code
        $kf = @([IO.Directory]::GetFiles((Join-Path $n1 'docs/second-brain/wiki/_team/dev-a')) | Where-Object { [IO.Path]::GetFileName($_).StartsWith('task-keep-', [StringComparison]::Ordinal) })
        Same '...task/keep''s file (alive on origin, never fetched, from the base) kept' 1 $kf.Count
        $kn = Join-Path $work 'kw/n'
        $p = Invoke-Ps @('-C', $kn, 'team', 'key', '--write', 'dev-new')
        Has 'team key --write from PowerShell, nothing of the key found: a provisional claim, said so' $p.Out '(this clone claims the key dev-new provisionally: no focus file or task record of it found in this clone''s bases, fetched branches and worktrees; fetch first if teammates may use this key: the first focus write here looks at the focus files again)'
        $r = Invoke-BashText ('G="' + $w + '/kw"; T() { local d="$1"; shift; bash "' + (P $toolSh) + '" -C "$d" "$@" > /dev/null; }' + $LF +
            'git -C "$G/n" worktree add -q -b task/n1 "$G/n1" origin/main && T "$G/n1" task new "First task" --key 2026-10-01-first && git -C "$G/n1" add -A && git -C "$G/n1" commit -qm rec && git -C "$G/n1" push -q origin HEAD:main && git -C "$G/n" fetch -q origin && git -C "$G/n" worktree add -q -b task/n2 "$G/n2" origin/main')
        Same '(its own task record merged)' 0 $r.Code
        $p = Invoke-Ps @('-C', $kn, 'team', 'key', '--write', 'dev-new')
        Has 'team key --write again from PowerShell while provisional: it stays provisional' $p.Out '(this clone''s claim of the key dev-new stays provisional'
        Same '...no records guide' $false (($p.Out + $p.Err).Contains('already exist'))
        $p = Invoke-Ps @('-C', (Join-Path $work 'kw/n2'), 'team', 'focus', 'my first focus')
        Same '...then a first focus from PowerShell: exit 0' 0 $p.Code
        Same '...and no guide' $false (($p.Out + $p.Err).Contains('already exist'))
        Has '...the claim made final, looking at the focus files only' $p.Out '(this clone now claims the key dev-new: no focus file of it found in this clone''s bases, fetched branches and worktrees; fetch first if teammates may use this key)'
        # R4 probe C(a): another person's focus file of the key arrives with a full fetch after key --write
        $r = Invoke-BashText ('G="' + $w + '/k4"; WK=docs/second-brain/wiki; T() { local d="$1"; shift; bash "' + (P $toolSh) + '" -C "$d" "$@" > /dev/null; }' + $LF +
            'mkdir -p "$G" && git init -q --bare -b main "$G/origin.git" && git init -q -b main "$G/seed" && git -C "$G/seed" config user.name s && git -C "$G/seed" config user.email s@example.com && mkdir -p "$G/seed/.sumela" "$G/seed/$WK" && printf "0.20.1\n" > "$G/seed/.sumela/VERSION" && printf "# Log\n" > "$G/seed/$WK/_LOG.md" && git -C "$G/seed" add -A && git -C "$G/seed" commit -qm init && git -C "$G/seed" remote add origin "$G/origin.git" && git -C "$G/seed" push -q origin main || exit 1' + $LF +
            'git clone -q "$G/origin.git" "$G/one" && git -C "$G/one" config user.name one && git -C "$G/one" config user.email one@example.com && git -C "$G/one" config sumela.devKey sam && git -C "$G/one" worktree add -q -b task/p1 "$G/p1" origin/main && T "$G/p1" team focus "person one" && git -C "$G/p1" add -A && git -C "$G/p1" commit -qm p1 && git -C "$G/p1" push -q -u origin HEAD 2> /dev/null || exit 1' + $LF +
            'git clone -q --single-branch -b main "$G/origin.git" "$G/two" && git -C "$G/two" config user.name two && git -C "$G/two" config user.email two@example.org')
        Same '(a single-branch clone; the key''s file on an unfetched branch)' 0 $r.Code
        $p = Invoke-Ps @('-C', (Join-Path $work 'k4/two'), 'team', 'key', '--write', 'sam')
        Has 'team key --write from PowerShell there: a provisional claim' $p.Out '(this clone claims the key sam provisionally'
        $r = Invoke-BashText ('G="' + $w + '/k4"; git -C "$G/two" fetch -q origin "+refs/heads/*:refs/remotes/origin/*" && git -C "$G/two" worktree add -q -b task/q1 "$G/q1" origin/main')
        $p = Invoke-Ps @('-C', (Join-Path $work 'k4/q1'), 'team', 'focus', 'person two')
        Same '...after a full fetch, the first focus write from PowerShell: the guide, exit 3' 3 $p.Code
        Has '...naming the file the fetch brought' $p.Err 'focus files or task records of sam already exist (on origin/task/p1)'
        Same '...still provisional' 'provisional:sam' (tgit -C (Join-Path $work 'k4/two') config --local --get sumela.devKeyClaimed)
    }

    # ------------------------------------------------------------------------------------------
    Write-Host '== t_ps_stat_cache_either_flavor'
    if ($onWindows) { Skip 'stat shims (Git Bash''s stat is GNU; the shims are POSIX sh scripts)' }
    else {
        $b5 = @'
W="__W__"; REALSTAT="$(command -v stat)"
if "$REALSTAT" -c '%s' -- / > /dev/null 2>&1; then RSZ="-c %s" RMT="-c %Y"; else RSZ="-f %z" RMT="-f %m"; fi
mkdir -p "$W/shim/gnu" "$W/shim/bsd"
cat > "$W/shim/gnu/stat" <<SHIM
#!/bin/sh
if [ "\$1" != "-c" ]; then echo "stat: cannot read file system information for '\$2': No such file or directory" >&2; exit 1; fi
fmt="\$2"; shift 2; [ "\$1" = "--" ] && shift
for f in "\$@"; do
  s=\$("$REALSTAT" $RSZ "\$f") && m=\$("$REALSTAT" $RMT "\$f") || exit 1
  printf '%s\n' "\$fmt" | sed -e "s#%s#\$s#g" -e "s#%Y#\$m#g" -e "s#%n#\$f#g"
done
SHIM
cat > "$W/shim/bsd/stat" <<SHIM
#!/bin/sh
if [ "\$1" != "-f" ]; then echo "stat: illegal option -- c" >&2; exit 1; fi
fmt="\$2"; shift 2; [ "\$1" = "--" ] && shift
for f in "\$@"; do
  s=\$("$REALSTAT" $RSZ "\$f") && m=\$("$REALSTAT" $RMT "\$f") || exit 1
  printf '%s\n' "\$fmt" | sed -e "s#%z#\$s#g" -e "s#%m#\$m#g" -e "s#%N#\$f#g"
done
SHIM
chmod +x "$W/shim/gnu/stat" "$W/shim/bsd/stat"
'@
        $r = Invoke-BashText ($b5.Replace('__W__', $w))
        Same '(the stat shims)' 0 $r.Code
        $oa = Join-Path $work 'own/a'
        $st = Join-Path (tgit -C $oa rev-parse --path-format=absolute --git-path sumela-wiki) 'team-stat.tsv'
        $old = New-Object DateTime 2020, 1, 1, 0, 0, 0, ([DateTimeKind]::Utc)
        foreach ($fl in @('gnu', 'bsd')) {
            $envs = @{ PATH = (Join-Path $work ('shim/' + $fl)) + [IO.Path]::PathSeparator + $env:PATH }
            $s = Invoke-Child $bash @((P $toolSh), '-C', $oa, 'team', 'show', '--mine') $work $envs
            Same ('bash with a ' + $fl + ' stat first in PATH: exit 0') 0 $s.Code
            Has ('...the stat cache names ' + $fl) ([IO.File]::ReadAllLines($st)[0]) ([string][char]9 + $fl + [char]9)
            [IO.File]::SetLastWriteTimeUtc($st, $old)
            $p = Invoke-Ps @('-C', $oa, 'team', 'show', '--mine')
            Same ('...PowerShell reads that cache: the same view') ($s.Out + $s.Err) ($p.Out + $p.Err)
            Same '...and leaves it as it was' 2020 ([IO.File]::GetLastWriteTimeUtc($st).Year)
        }
    }

    # ------------------------------------------------------------------------------------------
    Write-Host '== t_ps_tracked_cache_and_links'
    $rv = Join-Path $work 'fx/rv'
    $s = Compare-Twins 'a worktree whose branch tracks a forged cache and a dangling .gitignore link' @('-C', $rv, 'team', 'show')
    Same '...the tracked cache is never read' $false ($s.Out.Contains('TRACKED CACHE ROW'))
    Same '...nothing written through the link' $false ([IO.File]::Exists((Join-Path $work 'outside/planted')))

    # ------------------------------------------------------------------------------------------
    Write-Host '== t_ps_writes_run_through_bash'
    $p = Invoke-Ps @('-C', $C, 'team', 'key', '--detect')
    Same 'team key --detect from PowerShell: exit 0' 0 $p.Code
    Has '...through bash' $p.Out 'a hash of user.email: suits a public repository'
    $p = Invoke-Ps @('-C', $C, 'team', 'key', '--write', 'dev-c')
    Same 'team key --write from PowerShell: exit 0' 0 $p.Code
    Has '...files of the key exist: the guide' $p.Out 'focus files or task records of dev-c already exist'
    Same '...set' 'dev-c' (tgit -C $C config --local --get sumela.devKey)
    $p = Invoke-Ps @('-C', $C, 'team', 'key', '--write', 'dev-c', '--confirm')
    Same '--confirm from PowerShell: claimed' 'dev-c' (tgit -C $C config --local --get sumela.devKeyClaimed)
    $r = Invoke-BashText ('git -C "' + (P $C) + '" worktree add -q -b task/c1 "' + (P (Join-Path $work 'fx/c1')) + '" origin/main')
    $p = Invoke-Ps @('-C', (Join-Path $work 'fx/c1'), 'team', 'focus', 'c from PowerShell -- "quoted"')
    Same 'team focus from PowerShell: exit 0' 0 $p.Code
    $cd = Join-Path $work 'fx/c1/docs/second-brain/wiki/_team/dev-c'
    $mine = @([IO.Directory]::GetFiles($cd) | Where-Object { [IO.Path]::GetFileName($_).StartsWith('task-c1-', [StringComparison]::Ordinal) })
    Same '...one file for this branch' 1 $mine.Count
    if ($mine.Count -eq 1) { Has '...it landed' ([IO.File]::ReadAllText($mine[0], $utf8)) '- c from PowerShell -- "quoted"' }
    [void](Compare-Twins 'show --mine after it' @('-C', (Join-Path $work 'fx/c1'), 'team', 'show', '--mine'))
    $p = Invoke-Ps @('-C', (Join-Path $work 'fx/c1'), 'team', 'focus', ('bad ' + [char]0x202E + ' text'))
    Same 'a refused focus from PowerShell: exit 3' 3 $p.Code
    $p = Invoke-Ps @('-C', (Join-Path $work 'fx/c1'), 'team', 'focus', '--clear')
    Same 'team focus --clear from PowerShell: exit 0' 0 $p.Code
    # task attach from PowerShell runs through Git Bash: the push offer reaches pwsh users the same way
    [void](tgit -C $C config sumela.pushOnAttach offer)
    $p = Invoke-Ps @('-C', $C, 'task', 'new', 'Attach me', '--key', '2026-05-02-att')
    Same '(task new from PowerShell)' 0 $p.Code
    $r = Invoke-BashText ('git -C "' + (P $C) + '" worktree add -q -b task/att "' + (P (Join-Path $work 'fx/att')) + '" origin/main')
    $p = Invoke-Ps @('-C', $C, 'task', 'attach', '--task', '2026-05-02-att', '--worktree', (Join-Path $work 'fx/att'))
    Same 'task attach from PowerShell, sumela.pushOnAttach offer: exit 0' 0 $p.Code
    Has '...the offer, last: nothing was pushed, ask the user' $p.Out 'pushOnAttach: teammates see 2026-05-02-att in the team view only once task/att is pushed to origin. Nothing was pushed: nothing has left this machine. Ask the user; on a yes, run:'
    Has '...and the command' $p.Out (' push -u origin task/att')
    Same '...nothing left the machine' '' (tgit -C $C ls-remote origin refs/heads/task/att)
    # the command is offered only when it runs as it reads; the offer can never fail an attach
    $originRefs = tgit -C $C ls-remote origin
    $cfg = Join-Path (tgit -C $C rev-parse --path-format=absolute --git-common-dir) 'config'
    [IO.File]::AppendAllText($cfg, '[remote]' + $LF + "`tpushDefault = --receive-pack=touch pwned7" + $LF)
    $r = Invoke-BashText ('git -C "' + (P $C) + '" worktree add -q -b task/att5 "' + (P (Join-Path $work 'fx/att5')) + '" origin/main')
    $p = Invoke-Ps @('-C', $C, 'task', 'new', 'Attach five', '--key', '2026-05-02-att5')
    $p = Invoke-Ps @('-C', $C, 'task', 'attach', '--task', '2026-05-02-att5', '--worktree', (Join-Path $work 'fx/att5'))
    Same 'task attach from PowerShell, remote.pushDefault shaped like an option: exit 0' 0 $p.Code
    Has '...the offer without a command' $p.Out 'No command is offered: remote.pushDefault names a remote this clone does not list (git remote); ask the user to check it and push the branch by hand.'
    Same '...no push command printed (the setup commit line aside)' $false ([regex]::IsMatch($p.Out, 'git -C [^\n]* push '))
    Has '...a notice names the setting' $p.Err 'sumela.pushOnAttach: remote.pushDefault is ''--receive-pack=touch pwned7'', which is no remote this clone lists (git remote): no push command is offered'
    [void](tgit -C $C config --unset remote.pushDefault)
    $bidi = [string][char]0x202E
    [void](tgit -C $C remote add ('or' + $bidi + 'x') (Join-Path $work 'fx/origin.git'))
    [void](tgit -C $C config remote.pushDefault ('or' + $bidi + 'x'))
    $r = Invoke-BashText ('git -C "' + (P $C) + '" worktree add -q -b task/att6 "' + (P (Join-Path $work 'fx/att6')) + '" origin/main')
    $p = Invoke-Ps @('-C', $C, 'task', 'new', 'Attach six', '--key', '2026-05-02-att6')
    $p = Invoke-Ps @('-C', $C, 'task', 'attach', '--task', '2026-05-02-att6', '--worktree', (Join-Path $work 'fx/att6'))
    Same 'task attach from PowerShell, a remote with a bidi control: exit 0' 0 $p.Code
    Has '...no command: the remote''s name holds an invisible character' $p.Out 'No command is offered: the remote''s name holds an invisible character'
    Same '...no bidi character printed' $false (($p.Out + $p.Err).Contains($bidi))
    [void](tgit -C $C config --unset remote.pushDefault)
    [void](tgit -C $C remote remove ('or' + $bidi + 'x'))
    if ($onWindows) { Skip 'a forced failure of the offer (the git wrapper is a POSIX sh script)' }
    else {
        $gf = Join-Path $work 'gfail'; [void][IO.Directory]::CreateDirectory($gf)
        $realGit = (Get-Command git -CommandType Application | Select-Object -First 1).Source
        Write-Text (Join-Path $gf 'git') ('#!/bin/sh' + $LF + 'case "$*" in *sumela.pushOnAttach*) echo "fatal: a simulated config failure" >&2; exit 3 ;; esac' + $LF + 'exec "' + $realGit + '" "$@"' + $LF)
        [void](Invoke-BashText ('chmod +x "' + (P (Join-Path $gf 'git')) + '"'))
        $r = Invoke-BashText ('git -C "' + (P $C) + '" worktree add -q -b task/att7 "' + (P (Join-Path $work 'fx/att7')) + '" origin/main')
        $p = Invoke-Ps @('-C', $C, 'task', 'new', 'Attach seven', '--key', '2026-05-02-att7')
        $p = Invoke-Child $hostExe @('-NoProfile', '-File', $toolPs, '-C', $C, 'task', 'attach', '--task', '2026-05-02-att7', '--worktree', (Join-Path $work 'fx/att7')) $work @{ PATH = $gf + [IO.Path]::PathSeparator + $env:PATH }
        Same 'the offer fails (git config exits 3): task attach from PowerShell still exits 0' 0 $p.Code
        Has '...its own lines printed' $p.Out '2026-05-02-att7: attached to task/att7'
        Has '...one line says the offer failed' $p.Err 'task attach: the push offer (sumela.pushOnAttach) failed (above); 2026-05-02-att7 is attached all the same'
    }
    Same 'in every case nothing was pushed: origin''s refs unchanged' $originRefs (tgit -C $C ls-remote origin)
    Same '...and no command ran (no pwned7)' 0 @([IO.Directory]::GetFiles((Join-Path $work 'fx'), 'pwned7', [IO.SearchOption]::AllDirectories)).Count
    [void](tgit -C $C config --unset sumela.pushOnAttach)
    if ($mine.Count -eq 1) { Same '...the file is gone' $false ([IO.File]::Exists($mine[0])) }

    # ------------------------------------------------------------------------------------------
    Write-Host '== t_ps_scale_show'
    if ($env:SKIP_SCALE) { Skip 'SKIP_SCALE is set' }
    else {
        $b2 = @'
W="__W__"; D="$(printf '\302\267')"; MD="$(printf '\342\200\224')"; NOWS="$(date +%s)"; TODAY="$(date -u +%Y-%m-%d)"
WK=docs/second-brain/wiki
SC="$W/sc"; S="$SC/seed"
mkdir -p "$SC" && git init -q --bare -b main "$SC/origin.git" && git init -q -b main "$S" && git -C "$S" config user.name Seed && git -C "$S" config user.email seed@example.com || exit 1
mkdir -p "$S/.sumela" "$S/$WK/_tasks" "$S/$WK/_team" && printf '0.20.1\n' > "$S/.sumela/VERSION" && printf '.sumela/.wiki/\n' > "$S/.gitignore"
LC_ALL=C awk -v w="$S/$WK" -v dot="$D" -v md="$MD" -v now="$NOWS" '
  function iso(e,   d, r, z, era, doe, yoe, y, doy, mp, dd, mm) { d = int(e / 86400); r = e - d * 86400; z = d + 719468; era = int(z / 146097); doe = z - era * 146097
    yoe = int((doe - int(doe / 1460) + int(doe / 36524) - int(doe / 146096)) / 365); y = yoe + era * 400; doy = doe - (365 * yoe + int(yoe / 4) - int(yoe / 100))
    mp = int((5 * doy + 2) / 153); dd = doy - int((153 * mp + 2) / 5) + 1; mm = (mp < 10) ? mp + 3 : mp - 9; if (mm <= 2) y++
    return sprintf("%04d-%02d-%02dT%02d:%02d:%02dZ", y, mm, dd, int(r / 3600), int((r % 3600) / 60), r % 60) }
  BEGIN { split("active active active active paused done done done done abandoned", st, " ")
    for (i = 1; i <= 500; i++) { k = sprintf("2026-%02d-%02d-task-%03d", 1 + (i % 12), 1 + (i % 28), i); f = w "/_tasks/" k ".md"; c = iso(now - (i % 40) * 86400)
      printf "---\ntype: task\ntask: %s\ntitle: Generic task %03d\nowner: Dev %02d\nowner_key: dev-%02d\nstatus: %s\ncreated: %s\nspec: -\nplan: -\n---\n\n# Task %s Generic task %03d\n\n## Task Ground Rules\n\n- R1 %s %s %s user %s never call the network from a reader\n\n## Task Decisions\n\n- D1 %s %s %s user %s one fold table\n\n## Open Questions\n\n## Agent Notes\n\n## Continue Point\n\n### feature/t%03d\n- %s %s next step %03d %s checkpoint: -\n\n## Sessions\n\n## Close-out\n", k, i, 1 + (i % 12), 1 + (i % 12), st[1 + (i % 10)], c, md, i, dot, substr(c, 1, 10), dot, dot, dot, substr(c, 1, 10), dot, dot, i, c, dot, i, dot > f; close(f) }
    for (i = 1; i <= 12; i++) { system("mkdir -p " w "/_team/dev-" sprintf("%02d", i)); f = sprintf("%s/_team/dev-%02d/feature-t%03d-0000000%d.md", w, i, i, i % 10); printf "---\ntype: team-member\ndeveloper_key: dev-%02d\nbranch: feature/t%03d\n---\n\n## Focus\n- focus of developer %02d\nupdated: %s\n", i, i, i, iso(now - i * 86400) > f; close(f) } }' || exit 1
git -C "$S" add -A && git -C "$S" commit -qm records && git -C "$S" remote add origin "$SC/origin.git" && git -C "$S" push -q origin main || exit 1
i=1
while [ $i -le 20 ]; do
  n="$(printf '%02d' $i)"; git -C "$S" checkout -q -b "feature/open-$n" main
  for r in $((i * 7 % 500 + 1)) $((i * 13 % 500 + 1)) $((i * 29 % 500 + 1)); do
    f="$(ls "$S/$WK/_tasks" | sed -n "${r}p")"; printf -- '- D2 %s %s %s user %s decision on open branch %s\n' "$D" "$TODAY" "$D" "$D" "$n" >> "$S/$WK/_tasks/$f"
  done
  git -C "$S" add -A && git -C "$S" commit -qm "open $n" && git -C "$S" push -q origin "feature/open-$n" 2> /dev/null || exit 1
  i=$((i + 1))
done
git clone -q "$SC/origin.git" "$SC/a" && git -C "$SC/a" config sumela.devKey dev-01 && git -C "$SC/a" config user.email dev-01@example.com && git -C "$SC/a" config user.name a || exit 1
git -C "$SC/a" worktree add -q -b feature/mine "$SC/mine" origin/main
TZ=UTC touch -t 202601020304.05 "$SC/a/.git/FETCH_HEAD"
'@
        $r = Invoke-BashText ($b2.Replace('__W__', $w))
        if ($r.Code -ne 0) { Bad ('building the scale fixture: ' + $r.Out + $r.Err) }
        else {
            $sw = Join-Path $work 'sc/mine'
            $t0 = [Diagnostics.Stopwatch]::StartNew(); $p = Invoke-Ps @('-C', $sw, 'team', 'show'); $tcold = $t0.ElapsedMilliseconds
            $t0 = [Diagnostics.Stopwatch]::StartNew(); $p = Invoke-Ps @('-C', $sw, 'team', 'show'); $tp = $t0.ElapsedMilliseconds
            $t0 = [Diagnostics.Stopwatch]::StartNew(); $s = Invoke-Sh @('-C', $sw, 'team', 'show'); $ts = $t0.ElapsedMilliseconds
            if ([string]::Equals($s.Out, $p.Out, [StringComparison]::Ordinal) -and [string]::Equals($s.Err, $p.Err, [StringComparison]::Ordinal) -and ($s.Code -eq $p.Code)) { Ok "team show on the scale fixture: both twins agree (exit $($s.Code))" }
            else { Bad "team show on the scale fixture differs`n    bash:`n$($s.Out)$($s.Err)    pwsh:`n$($p.Out)$($p.Err)" }
            Write-Host "  time  team show, cached base: bash $ts ms, pwsh $tp ms (pwsh with its own cache cold: $tcold ms; each includes starting the process)"
            $t0 = [Diagnostics.Stopwatch]::StartNew(); $e = Invoke-Child $hostExe @('-NoProfile', '-Command', 'exit 0') $work $null; $tstart = $t0.ElapsedMilliseconds
            Write-Host "  time  starting pwsh alone: $tstart ms"
            [void](Compare-Twins 'team show --section on the scale fixture' @('-C', $sw, 'team', 'show', '--section'))
            [void](Compare-Twins 'team show --all on the scale fixture' @('-C', $sw, 'team', 'show', '--all'))
        }
    }

    # ------------------------------------------------------------------------------------------
    Write-Host '== t_ps_scale_wsf_build'
    if ($env:SKIP_SCALE) { Skip 'SKIP_SCALE is set' }
    else {
        $b3 = @'
W="__W__"; . "__REPO__/tests/lib/wiki-scale-fixture.sh"
D="$(printf '\302\267')"; TODAY="$(date -u +%Y-%m-%d)"
wsf_build "$W/wsf" > "$W/wsf.log" 2>&1 || { tail -3 "$W/wsf.log"; exit 1; }
git -C "$WSF_MAIN" config sumela.devKey dev-02 || exit 1
i=1; while [ $i -le 14 ]; do T="$W/wsf/$(printf 'wt-%02d' $i)"; f="$(ls "$T/docs/second-brain/wiki/_tasks" | sed -n "$((i * 12))p")"; printf -- '\n- D3 %s %s %s user %s uncommitted\n' "$D" "$TODAY" "$D" "$D" >> "$T/docs/second-brain/wiki/_tasks/$f"; i=$((i + 1)); done
mkdir -p "$W/gw" && printf '#!/bin/sh\nprintf "%%s\\n" "$*" >> "$GITLOG"\nexec %s "$@"\n' "$(command -v git)" > "$W/gw/git" && chmod +x "$W/gw/git"
'@
        $t0 = [Diagnostics.Stopwatch]::StartNew()
        $r = Invoke-BashText ($b3.Replace('__W__', $w).Replace('__REPO__', (P $repoRoot)))
        if ($r.Code -ne 0) { Bad ('building wsf_build: ' + $r.Out + $r.Err) }
        else {
            Ok "R1-21's scale fixture (wsf_build; $($t0.ElapsedMilliseconds) ms)"
            $lib = Join-Path $work 'lib-entry.ps1'
            Write-Text $lib (@'
param([string]$Dir, [string]$ToolDir, [string]$Root)
[Threading.Thread]::CurrentThread.CurrentCulture = [Globalization.CultureInfo]::InvariantCulture
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$script:WikiToolDir = $ToolDir; $script:WikiTool = [IO.Path]::Combine($ToolDir, 'sumela-wiki.ps1'); $script:WikiToolRoot = $Root; $script:WikiSub = 'team'
. ([IO.Path]::Combine($ToolDir, 'lib/wiki-common.ps1'))
. ([IO.Path]::Combine($ToolDir, 'lib/wiki-team.ps1'))
Initialize-WikiAnchor $Dir
[void](Import-WikiBases)
# what the digest holds already: its for-each-ref, the worktree list, the common dir and git path
$a = @('-C', $Dir, 'for-each-ref', '--sort=-committerdate', '--format=%(refname)%09%(committerdate:unix)%09%(symref)%09%(tree)')
foreach ($b in $script:WikiBaseRefs) { $a += ('--no-merged=' + $b) }
$fer = [string[]]@(& git @a refs/heads refs/remotes)
$wtl = [string[]]@(& git -C $Dir worktree list --porcelain)
$cd = [string](& git -C $Dir rev-parse --path-format=absolute --git-common-dir)
$gp = [string](& git -C $Dir rev-parse --path-format=absolute --git-path sumela-wiki)
$sw = [Diagnostics.Stopwatch]::StartNew(); $t1 = Get-WikiTeamText 'section' $false $fer $wtl $cd $gp; $c = $sw.ElapsedMilliseconds
$sw = [Diagnostics.Stopwatch]::StartNew(); $t2 = Get-WikiTeamText 'section' $false $fer $wtl $cd $gp; $h = $sw.ElapsedMilliseconds
[Console]::Out.Write('TIMES ' + $c + ' ' + $h + "`n" + $t1)
'@)
            foreach ($d in @((Join-Path $work 'wsf/wt-01'), (Join-Path $work 'wsf/main'))) {
                $nm = [IO.Path]::GetFileName($d)
                [void](Invoke-Sh @('-C', $d, 'team', 'show'))
                $bs = 999999; for ($k = 0; $k -lt 3; $k++) { $t0 = [Diagnostics.Stopwatch]::StartNew(); $s = Invoke-Sh @('-C', $d, 'team', 'show'); if ($t0.ElapsedMilliseconds -lt $bs) { $bs = $t0.ElapsedMilliseconds } }
                $t0 = [Diagnostics.Stopwatch]::StartNew(); $p = Invoke-Ps @('-C', $d, 'team', 'show'); $pc = $t0.ElapsedMilliseconds
                $pb = 999999; for ($k = 0; $k -lt 3; $k++) { $t0 = [Diagnostics.Stopwatch]::StartNew(); $p = Invoke-Ps @('-C', $d, 'team', 'show'); if ($t0.ElapsedMilliseconds -lt $pb) { $pb = $t0.ElapsedMilliseconds } }
                if ([string]::Equals($s.Out, $p.Out, [StringComparison]::Ordinal) -and [string]::Equals($s.Err, $p.Err, [StringComparison]::Ordinal) -and ($s.Code -eq $p.Code)) { Ok "team show on wsf_build ($nm): both twins agree (exit $($s.Code))" }
                else { Bad "team show on wsf_build ($nm) differs`n    bash:`n$($s.Out)$($s.Err)    pwsh:`n$($p.Out)$($p.Err)" }
                $spawns = 'not counted on Windows'
                if (-not $onWindows) {
                    $gl = Join-Path $work 'git.log'
                    foreach ($which in @('bash', 'pwsh')) {
                        Write-Text $gl ''
                        $envs = @{ PATH = (Join-Path $work 'gw') + [IO.Path]::PathSeparator + $env:PATH; GITLOG = $gl }
                        if ($which -ceq 'bash') { [void](Invoke-Child $bash (@((P $toolSh)) + @('-C', $d, 'team', 'show')) $work $envs) }
                        else { [void](Invoke-Child $hostExe (@('-NoProfile', '-File', $toolPs) + @('-C', $d, 'team', 'show')) $work $envs) }
                        if ($which -ceq 'bash') { $nb = @([IO.File]::ReadAllLines($gl)).Count } else { $np = @([IO.File]::ReadAllLines($gl)).Count }
                    }
                    $spawns = "git spawns: bash $nb, pwsh $np"
                }
                $lt = ''; $lc = -1; $lh = -1; $lcs = New-Object System.Collections.Generic.List[string]
                for ($k = 0; $k -lt 3; $k++) {
                    $l = Invoke-Child $hostExe @('-NoProfile', '-File', $lib, $d, $toolDir, $repoRoot) $work $null
                    if ($l.Code -eq 0 -and $l.Out.StartsWith('TIMES ', [StringComparison]::Ordinal)) {
                        $nl = $l.Out.IndexOf([char]10); $tt = $l.Out.Substring(6, $nl - 6).Split(' '); $lcs.Add($tt[0])
                        if (($lc -lt 0) -or ([int]$tt[0] -lt $lc)) { $lc = [int]$tt[0]; $lh = [int]$tt[1] }
                        $lt = $l.Out.Substring($nl + 1)
                    }
                }
                $ss = Invoke-Sh @('-C', $d, 'team', 'show', '--section')
                Same "...the library entry (in process, the caller's for-each-ref, worktree list and paths) prints what show --section prints ($nm)" $ss.Out $lt
                Write-Host "  time  team show on wsf_build ($nm): bash CLI cached best $bs ms; pwsh CLI first $pc ms, cached best $pb ms; pwsh library entry in process: first call $lc ms, second $lh ms; $spawns"
                if (($lc -ge 0) -and ($lc -le (1500 * $timeFactor))) { Ok "...the library entry's first call in a process (what a digest pays) within $(1500 * $timeFactor) ms, best of 3 processes ($lc ms of $([string]::Join(', ', $lcs.ToArray())); a second call $lh ms)" } else { Bad "...the library entry's first call in a process (what a digest pays) within $(1500 * $timeFactor) ms, best of 3 processes ($lc ms of $([string]::Join(', ', $lcs.ToArray())); a second call $lh ms)" }
                if ($pb -le (2000 * $timeFactor)) { Ok "...the pwsh CLI, process start included, within $(2000 * $timeFactor) ms ($pb ms)" } else { Bad "...the pwsh CLI, process start included, within $(2000 * $timeFactor) ms ($pb ms)" }
            }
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
Write-Host "test_wiki_team.ps1: $($script:pass) passed, $($script:fail) failed"
if ($script:fail -gt 0) { exit 1 }
exit 0
