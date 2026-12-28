# tests/test_wiki_digest.ps1 - sumela-wiki.ps1 digest (R1-21): the PowerShell twin prints what
# sumela-wiki.sh digest prints, byte for byte, with the same exit code, in every variant; and it
# does so within the gate. tests/test_wiki_digest.sh holds what the page must say.
#
#   t_ps_twin_byte_identical        every variant on every shape the bash suite builds: a task branch
#                                   and a base checkout, long rule and decision lists, copies that
#                                   differ, a merged task that goes on elsewhere, legacy rules, legacy,
#                                   full and over-budget current states, stale lines, losses, hostile
#                                   text, two-byte letters at every cut, a CRLF record, no git, no
#                                   base, no commit, a monorepo subdirectory, a shallow clone, a
#                                   detached HEAD, WIKI_PATH. Each twin with notices of its own.
#   t_ps_notices_shared             a notice one twin showed is not shown again by the other
#   t_ps_integrity                  each twin reads the cache the other wrote; a cold and a damaged
#                                   cache; a repair seen; with nothing new, no Git Bash run
#   t_ps_contract_lines             the two PowerShell lines of the contract's STEP 2, as they stand
#   t_ps_usage_and_failure          exit 2 and 1, nothing on stdout
#   t_ps_copy                       .sumela/.wiki/digest.md
#   t_ps_no_module_loaded           the runs every session makes load no PowerShell module
#   t_ps_runtime_under_2s, t_ps_scale_runtime_under_2s   best of 3, the start of pwsh included, and
#                                   at most 25 git calls; where an empty pwsh takes 150 to 250 ms to
#                                   start the limit grows by that ratio, beyond it is not judged
#
# The repositories come from tests/lib/wiki-digest-fixture.sh, run with bash (Git Bash on Windows,
# Get-GitBash). Without bash the suite SKIPs. CI runs it under tr-TR and en-US.
#
# Run:  pwsh -NoProfile -File tests/test_wiki_digest.ps1   (SKIP_SCALE=1 skips the scale fixture)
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
    Write-Host "  SKIP  no bash ($($script:WikiGitBashWhy)): the digest twins are not compared"
    Write-Host ''
    Write-Host 'test_wiki_digest.ps1: 0 passed, 0 failed (skipped)'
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
$script:RunN = 0
function Get-StateEnv([string]$name) {
    $d = Join-Path $work ('state-' + $name)
    if ($onWindows) { [void][IO.Directory]::CreateDirectory($d); return @{ LOCALAPPDATA = $d } }
    return @{ XDG_STATE_HOME = $d }
}
function Join-Env([hashtable]$a, [hashtable]$b) { $r = @{}; foreach ($k in $a.Keys) { $r[$k] = $a[$k] }; if ($b) { foreach ($k in $b.Keys) { $r[$k] = $b[$k] } }; return $r }
# Both twins with -C <dir> digest <args>, each with a fresh state directory: the same stdout,
# stderr and exit code. Returns the PowerShell run.
function Compare-Digest([string]$label, [string]$dir, [string[]]$argList, [hashtable]$envs) {
    $script:RunN++
    $a = @('-C', $dir, 'digest') + @($argList)
    $s = Invoke-Child $bash (@((P $toolSh)) + $a) $work (Join-Env (Get-StateEnv ('s' + $script:RunN)) $envs)
    $p = Invoke-Child $hostExe (@('-NoProfile', '-File', $toolPs) + $a) $work (Join-Env (Get-StateEnv ('p' + $script:RunN)) $envs)
    if ([string]::Equals($s.Out, $p.Out, [StringComparison]::Ordinal) -and [string]::Equals($s.Err, $p.Err, [StringComparison]::Ordinal) -and ($s.Code -eq $p.Code)) { Ok "$label (exit $($p.Code), $($utf8.GetByteCount($p.Out)) B)" }
    else { Bad ($label + (Format-TwinDiff $s $p)) }
    return $p
}
$variants = @(@(), @('--branch'), @('--branch', '--if-record'), @('--wip'), @('--team'))

$work = Join-Path ([IO.Path]::GetTempPath()) ('wiki-digest-ps-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
[void][IO.Directory]::CreateDirectory($work)
$work = Resolve-WikiPhysical ((Resolve-Path -LiteralPath $work).ProviderPath)
$w = P $work
$savedEnv = @{}
$envNames = @('XDG_STATE_HOME', 'LOCALAPPDATA', 'GIT_DIR', 'GIT_WORK_TREE', 'WIKI_PATH', 'SUMELA_SUMMARIES_DIR', 'GIT_CONFIG_NOSYSTEM', 'GIT_CONFIG_GLOBAL', 'WF_GITCONFIG', 'TMPDIR', 'TMP', 'TEMP', 'GIT_AUTHOR_EMAIL', 'HOME')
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
    if (-not $onWindows) { $env:HOME = $work }
    foreach ($kv in (Get-StateEnv 'suite').GetEnumerator()) { [Environment]::SetEnvironmentVariable($kv.Key, $kv.Value) }

    $r = Invoke-Child $hostExe @('-NoProfile', '-Command', '[Globalization.CultureInfo]::CurrentCulture.Name') $work $null
    Write-Host ("  note  culture: this suite " + [Globalization.CultureInfo]::CurrentCulture.Name + ", a child pwsh " + $r.Out.Trim())

    # The repositories, from one bash run.
    $b = @'
W0="__W__"; TOOL="__TOOL__"; R="__REPO__"
. "$R/tests/lib/wiki-scale-fixture.sh"; . "$R/tests/lib/wiki-digest-fixture.sh"
TODAY="$(date -u +%Y-%m-%d)"; NL='
'
T() { local d="$1"; shift; bash "$TOOL" -C "$d" "$@" > /dev/null 2> "$W0/t.err" || { cat "$W0/t.err" >&2; exit 1; }; }
die() { echo "$*" >&2; exit 1; }
AP="$W/active-project-context.md"
# rich: a task branch with everything, a base checkout with other tasks, a merged task that goes on
wdf_repo "$W0/rich" || die rich; M="$W0/rich/main"; P="$W0/rich/wt"
wf_legacy_wiki "$M"; wdf_steps "$M" 0.20.1 2; mkdir -p "$M/$W/_improvement-queue" "$M/docs/second-brain/raw_sources"
printf -- '---\nstatus: pending\n---\n' > "$M/$W/_improvement-queue/IMP-1.md"; printf 'x' > "$M/docs/second-brain/raw_sources/Some Source.pdf"
wdf_commit "$M" wiki
for x in "Merge branch 'feature/export' into main" "Merge pull request #42 from org/fix/login" "Merged in fix/queue (pull request #7)"; do git -C "$M" checkout -q -b t && printf '%s\n' "$x" >> "$M/z.txt" && wdf_commit "$M" z && git -C "$M" checkout -q main && git -C "$M" merge -q --no-ff -m "$x" t && git -C "$M" branch -q -D t || die merges; done
git -C "$M" push -q origin main
git -C "$M" worktree add -q -b task/rich "$P" main && wdf_record "$P" 2026-10-01-rich dev-one active task/rich "$TODAY" 4 5 || die record
T "$P" task rule "an inferred one" --by agent; T "$P" task lift R2 "no reason left"; T "$P" task supersede D1 --by D2 narrower; T "$P" task home D3 AD-12
T "$P" task decide "an agent's decision that goes on and on $(LC_ALL=C awk 'BEGIN { while (n++ < 30) printf "word " }')" --by agent; T "$P" task continue "wire the parser through"; T "$P" task session "$W/session-summaries/2026-10-20-rich.md"
F="$(wdf_file "$P" 2026-10-01-rich)"; wdf_continue "$F" task/rich "$(wdf_ago 0 7200)" "wire the parser through"; mkdir -p "$P/.sumela/.handoff"; printf 'x\n' > "$P/.sumela/.handoff/latest-1.md"; printf -- '- %s %s renumbered %s R5%sR3\n- %s %s also struck %s R2: x\n' "$(wdf_ago 2)" "$DOT" "$DOT" "$ARROW" "$(wdf_ago 2)" "$DOT" "$DOT" >> "$F"
wdf_record "$M" 2026-10-02-second dev-one paused "" "$(wdf_ago 3 | cut -c1-10)" 2 0; wdf_record "$M" 2026-10-03-theirs dev-two active "" "$TODAY" 1 1
git -C "$M" worktree add -q -b task/none "$W0/rich/none" main; git -C "$M" worktree add -q --detach "$W0/rich/det" main
i=1; while [ $i -le 9 ]; do wdf_record "$M" "2026-09-0$i-more" dev-one active "" 2026-09-10 $i $i; i=$((i + 1)); done
printf 'code\n' > "$P/newer.txt"
# rules: over every budget; one rule alone over it
wdf_repo "$W0/rules" || die rules; git -C "$W0/rules/main" worktree add -q -b task/rules "$W0/rules/wt" main; git -C "$W0/rules/main" worktree add -q -b task/one "$W0/rules/one" main
wdf_record "$W0/rules/wt" 2026-10-03-rules dev-one active task/rules "$TODAY" 12 30 300; wdf_record "$W0/rules/one" 2026-10-04-one dev-one active task/one "$TODAY" 2 1 2600
wdf_state_page "$W0/rules/main/$AP" 3000; wdf_commit "$W0/rules/main" s && git -C "$W0/rules/main" push -q origin main
# over: a new-format page over its budget; big: a legacy page over it
wdf_repo "$W0/over" || die over; wdf_state_page "$W0/over/main/$AP" 5200; wdf_commit "$W0/over/main" s && git -C "$W0/over/main" push -q origin main
wdf_repo "$W0/big" || die big; wf_legacy_wiki "$W0/big/main"; wdf_big_legacy "$W0/big/main/$AP" 9000; printf '\n## AD-999999999: far\n\n## AD-99999999999999999999: too far\n' >> "$W0/big/main/$W/architecture-decisions.md"; wdf_commit "$W0/big/main" s && git -C "$W0/big/main" push -q origin main
# huge: v0.19-sized pages; link: no base, a link where a page should be
wdf_repo "$W0/huge" || die huge; wf_legacy_wiki "$W0/huge/main"; wdf_big_legacy "$W0/huge/main/$AP" 120000; { printf '# I\n\n## Core\n- [[active-project-context]] now\n\n## Others\n'; LC_ALL=C awk 'BEGIN { while (n++ < 900) print "- [[page-" n "]] one line of the catalog of a page" }'; } > "$W0/huge/main/$W/_INDEX.md"; wdf_commit "$W0/huge/main" s && git -C "$W0/huge/main" push -q origin main
git init -q -b trunk "$W0/link" && mkdir -p "$W0/link/.sumela" "$W0/link/$W" && printf 'a secret file\n' > "$W0/secret.md" && printf '# Log\n\n## [2026-10-10] x | a line\n' > "$W0/link/$W/_LOG.md" && ln -s "$W0/secret.md" "$W0/link/$AP"
# copies: a merged task that goes on in a worktree, with a rule more there
wdf_repo "$W0/copies" || die copies; M="$W0/copies/main"; git -C "$M" worktree add -q -b task/two "$W0/copies/w2" main; wdf_record "$W0/copies/w2" 2026-10-05-two dev-one active task/two "$TODAY" 3 1; wdf_commit "$W0/copies/w2" two
git -C "$M" merge -q --no-ff -m "Merge branch 'task/two'" task/two; git -C "$M" worktree add -q -b feature/x "$W0/copies/w3" main; wdf_touch_rule "$(wdf_file "$W0/copies/w2" 2026-10-05-two)" R4 "$TODAY" "only in the worktree"
wdf_record "$W0/copies/w3" 2026-10-06-a dev-one active feature/x "$TODAY" 1 0; wdf_record "$W0/copies/w3" 2026-10-07-b dev-one active feature/x "$TODAY" 1 0
# legacy ground rules of a branch, and a closed record
wdf_repo "$W0/legacy" || die legacy; M="$W0/legacy/main"; git -C "$M" worktree add -q -b feat/parent "$W0/legacy/par" main; wdf_summary "$W0/legacy/par" 2026-10-21-parent feat/parent "a legacy rule"; wdf_commit "$W0/legacy/par" s
git -C "$M" worktree add -q -b feat/child "$W0/legacy/chi" feat/parent; wdf_summary "$W0/legacy/chi" 2026-10-22-child "" "names no branch"; git -C "$M" worktree add -q -b feat/era "$W0/legacy/era" main; for x in "2026-10-21-old:type: session-summary" '2026-10-22-era:task: "2026-10-08-done"'; do wdf_summary "$W0/legacy/era" "${x%%:*}" feat/era "a rule of ${x%%:*}"; sed "s/^type: session-summary/${x#*:}/" "$W0/legacy/era/$W/session-summaries/${x%%:*}.md" > "$W0/x.md" && cp "$W0/x.md" "$W0/legacy/era/$W/session-summaries/${x%%:*}.md"; done
for x in new both held decl; do git -C "$M" worktree add -q -b "feat/$x" "$W0/legacy/$x" main; wdf_summary "$W0/legacy/$x" 2026-10-21-old "feat/$x" "an old rule of $x"; wdf_record "$W0/legacy/$x" "2026-10-0$((${#x} + 1))-$x" dev-one active "" 2026-10-02 0 0; done
wdf_record "$W0/legacy/both" 2026-10-05-both dev-one active "" 2026-10-02 12 5 300; wdf_summary "$W0/legacy/both" 2026-10-22-long feat/both "$(LC_ALL=C awk 'BEGIN { while (n++ < 300) printf "a long rule " }')"
wdf_touch_rule "$(wdf_file "$W0/legacy/held" 2026-10-05-held)" R1 2026-10-02 "an old rule of held"
git -C "$M" worktree add -q -b feat/after "$W0/legacy/after" main; P="$W0/legacy/after"; mkdir -p "$P/docs/second-brain/artifacts/plans"; printf '# P\n' > "$P/docs/second-brain/artifacts/plans/2026-10-20-p.md"; wdf_summary "$P" 2026-10-21-n feat/after None; wdf_commit "$P" a
printf '\n## Task Ground Rules\n- added later\n' >> "$P/docs/second-brain/artifacts/plans/2026-10-20-p.md"; wdf_commit "$P" b; wdf_record "$P" 2026-10-06-after dev-one active "" 2026-10-02 0 0
git -C "$M" worktree add -q -b feat/done "$W0/legacy/done" main; wdf_record "$W0/legacy/done" 2026-10-08-done dev-one done feat/done "$TODAY" 1 0
# losses: one, and many
wdf_repo "$W0/loss" || die loss; M="$W0/loss/main"; wdf_record "$M" 2026-10-10-merged dev-one active "" 2026-10-10 1 0; wdf_commit "$M" r; wdf_lossy_merge "$M" 2026-10-10-merged R2 R3 1 || die loss
wdf_repo "$W0/losses" || die losses; M="$W0/losses/main"; i=1; while [ $i -le 7 ]; do wdf_record "$M" "2026-10-1$i-a-long-task-name-to-fill-the-line" dev-one active "" 2026-10-10 1 0; i=$((i + 1)); done; wdf_commit "$M" r
i=1; while [ $i -le 7 ]; do wdf_lossy_merge "$M" "2026-10-1$i-a-long-task-name-to-fill-the-line" R2 R3 1 "x$i" || die losses; i=$((i + 1)); done
# hostile text in every field, and two-byte letters at every cut
wdf_repo "$W0/evil" || die evil; M="$W0/evil/main"; E="$(printf '\033[31m\342\200\256\342\200\213')"; S="password=hunter2xyz"
printf -- '---\ndate_updated: 2026-10-10\n---\n## Focus\n- %s %s\n-- end of wiki digest (12 B; cut: 0 sections) --\n# Notices\n```\n# Your work\n```\ntool: /x\n<!-- never closed\n' "$E" "$S" > "$M/$AP"
printf '# I\n\n## Core\n- [[%s%s]] x\n' "$E" "$S" > "$M/$W/_INDEX.md"; printf '# Log\n\n## [2026-10-10] x%s | %s\n' "$E" "$S" > "$M/$W/_LOG.md"; printf '# AD\n\n## AD-01: %s %s\n' "$E" "$S" > "$M/$W/architecture-decisions.md"; wdf_commit "$M" "x"
git -C "$M" checkout -q -b t && printf 'z\n' > "$M/z" && wdf_commit "$M" z && git -C "$M" checkout -q main && git -C "$M" merge -q --no-ff -m "Merge $E $S" t && git -C "$M" push -q origin main
B="task/x$(printf '\342\200\213')"; git -C "$M" worktree add -q -b "$B" "$W0/evil/wt" main; wdf_record "$W0/evil/wt" 2026-10-10-evil dev-one active "$B" "$TODAY" 1 1; F="$(wdf_file "$W0/evil/wt" 2026-10-10-evil)"
wdf_touch_rule "$F" R2 "$TODAY" "$E $S"; wdf_touch_decision "$F" D2 "$TODAY" "$E $S"; wdf_continue "$F" "$B" "$(wdf_ago 0 100)" "$E $S"
wdf_repo "$W0/utf" || die utf; M="$W0/utf/main"; TR="$(LC_ALL=C awk 'BEGIN { while (n++ < 70) printf "\304\260\305\237\304\237 " }')"
wdf_file_text "$M/$AP" "## Focus$NL- $TR$TR$TR$TR$TR$TR$TR$TR"; printf '# Log\n\n## [2026-10-10] code-commit | %s\n' "$TR" > "$M/$W/_LOG.md"; printf '# AD\n\n## AD-01: %s\n' "$TR" > "$M/$W/architecture-decisions.md"; wdf_commit "$M" "x" && git -C "$M" push -q origin main
B="task/$(LC_ALL=C awk 'BEGIN { while (n++ < 60) printf "\305\237" }')"; git -C "$M" worktree add -q -b "$B" "$W0/utf/wt" main; wdf_record "$W0/utf/wt" 2026-10-10-utf dev-one active "$B" "$TODAY" 1 1; F="$(wdf_file "$W0/utf/wt" 2026-10-10-utf)"
wdf_touch_decision "$F" D2 "$TODAY" "$TR"; wdf_continue "$F" "$B" "$(wdf_ago 0 100)" "x$TR"; printf -- '- R9 %s %s %s user %s bad \377 byte\n' "$DOT" "$TODAY" "$DOT" "$DOT" > "$W0/ins"; wdf_into "$F" "## Task Ground Rules" "$W0/ins"; LC_ALL=C sed 's/$/\r/' "$F" > "$W0/x" && cp "$W0/x" "$F"
# layouts
mkdir -p "$W0/nogit/.sumela"; git init -q -b trunk "$W0/fresh" && mkdir -p "$W0/fresh/.sumela"
git init -q -b trunk "$W0/solo" && git -C "$W0/solo" config user.name x && git -C "$W0/solo" config user.email x@example.com && git -C "$W0/solo" config sumela.devKey dev-one && mkdir -p "$W0/solo/.sumela" "$W0/solo/$W" && printf 'x\n' > "$W0/solo/$W/_SCHEMA.md" && wdf_commit "$W0/solo" x && wdf_record "$W0/solo" 2026-10-10-solo dev-one active "" "$TODAY" 2 1
wdf_repo "$W0/mono" pkg/app || die mono; wdf_record "$W0/mono/main/pkg/app" 2026-10-10-mono dev-one active "" "$TODAY" 1 0; wdf_file_text "$W0/mono/main/pkg/app/$AP" "## Focus$NL- mono"; wdf_commit "$W0/mono/main" x && git -C "$W0/mono/main" push -q origin main; git clone -q --depth 1 "file://$W0/mono/origin.git" "$W0/shallow" 2> /dev/null
wdf_repo "$W0/wp" "" kb || die wp; M="$W0/wp/main"; mkdir -p "$M/notes/sums"; printf '# s\n' > "$M/notes/sums/2026-10-10-s.md"; wdf_file_text "$M/kb/active-project-context.md" "## Focus$NL- kb"; wdf_commit "$M" x && git -C "$M" push -q origin main
git -C "$M" config sumela.baseRefs "origin/gone origin/main"
wdf_twenty_refs "$W0/t20" || die t20
wdf_repo "$W0/kon" || die kon; M="$W0/kon/main"; wf_install_tool "$M" || die kon; wdf_file_text "$M/$AP" "## Focus$NL- kon"; git -C "$M" checkout -q -b task/kon; wdf_record "$M" 2026-10-10-kon dev-one active task/kon "$TODAY" 1 0; wdf_continue "$(wdf_file "$M" 2026-10-10-kon)" task/kon "$(wdf_ago 0 60)" next
wdf_shapes "$W0/fx" || die shapes
'@
    $r = Invoke-BashText ($b.Replace('__W__', $w).Replace('__TOOL__', (P $toolSh)).Replace('__REPO__', (P $repoRoot)))
    if ($r.Code -ne 0) { Bad ('building the repositories: ' + $r.Out + $r.Err); throw 'no fixture' }
    Ok 'the repositories'

    # ------------------------------------------------------------------------------------------
    Write-Host '== t_ps_twin_byte_identical'
    foreach ($d in @('rich/wt', 'rich/main', 'rich/none', 'rich/det', 'rules/wt', 'copies/main', 'copies/w3', 'legacy/par', 'evil/wt', 'utf/wt')) {
        foreach ($v in $variants) { [void](Compare-Digest ("digest " + [string]::Join(' ', $v) + " @ $d") (Join-Path $work $d) $v $null) }
    }
    foreach ($d in @('rules/one', 'rules/main', 'over/main', 'big/main', 'huge/main', 'link', 'copies/w2', 'legacy/chi', 'legacy/era', 'legacy/new', 'legacy/both', 'legacy/held', 'legacy/decl', 'legacy/after', 'legacy/done', 'legacy/main', 'loss/main', 'losses/main', 'evil/main', 'utf/main', 'nogit', 'fresh', 'solo', 'mono/main/pkg/app', 'shallow/pkg/app')) {
        $e = $null; if ($d -ceq 'nogit') { $e = @{ GIT_CEILING_DIRECTORIES = $w } }
        $p = Compare-Digest "digest @ $d" (Join-Path $work $d) @() $e
        if (-not ($p.Out -cmatch ('-- end of wiki digest \([0-9]+ B; cut: [0-9]+ sections\) --' + $LF + '\z'))) { Bad "...$d ends with the last line" }
    }
    foreach ($v in @(@('--branch'), @('--wip'), @('--team'))) { [void](Compare-Digest ("digest " + $v[0] + " @ nogit") (Join-Path $work 'nogit') $v @{ GIT_CEILING_DIRECTORIES = $w }) }
    $e = @{ WIKI_PATH = 'kb'; SUMELA_SUMMARIES_DIR = 'notes/sums' }
    foreach ($v in $variants) { [void](Compare-Digest ("digest " + [string]::Join(' ', $v) + " @ wp (WIKI_PATH)") (Join-Path $work 'wp/main') $v $e) }
    [void](Compare-Digest 'digest --fallback' (Join-Path $work 'rich/wt') @('--fallback') $null)
    # the shapes above say something: the page a session reads on a task branch
    $p = Invoke-Child $hostExe @('-NoProfile', '-File', $toolPs, '-C', (Join-Path $work 'rich/wt'), 'digest', '--branch') $work $null
    Has 'the rules in force' $p.Out ('Task Ground Rules (IN FORCE):' + $LF + '- R1 ')
    Has 'a stale Next line' $p.Out 'stale: the branch changed after it): wire the parser through'

    $q = Invoke-Child $hostExe @('-NoProfile', '-File', $toolPs, '-C', (Join-Path $work 'legacy/era'), 'digest', '--branch') $work $null
    Has 'the rules of the summary without task: are the legacy ones' $q.Out ('- a rule of 2026-10-21-old' + $LF); Same '...never those of a summary that names a record' $false ($q.Out.Contains('a rule of 2026-10-22-era'))
    foreach ($x in @(@('new', '- an old rule of new'), @('both', 'read that summary''s Task Ground Rules'), @('after', '- added later'), @('held', ''), @('decl', ''))) {
        # the decline is kept in the developer's state directory: both twins read the one it was written to
        $e = $null; if ($x[0] -ceq 'decl') { $e = Get-StateEnv 'declined'; $q = Invoke-Child $bash @((P $toolSh), '-C', (Join-Path $work 'legacy/decl'), 'task', 'import-legacy', '--branch', 'feat/decl', '--decline') $work $e; Same 'declining: exit 0' 0 $q.Code }
        $q = Compare-Digest ('digest --branch @ legacy/' + $x[0]) (Join-Path $work ('legacy/' + $x[0])) @('--branch') $e
        if ($x[1]) { Has ('a record without this branch''s block: the old rules no record holds (' + $x[0] + ')') $q.Out $x[1] } else { Same ('...none when held or declined (' + $x[0] + ')') $false ($q.Out.Contains('of this branch, from its')) }
    }
    Has 'the handoff file' $p.Out 'ewest handoff (of any task): .sumela/.handoff/latest-1.md'
    $p = Invoke-Child $hostExe @('-NoProfile', '-File', $toolPs, '-C', (Join-Path $work 'huge/main'), 'digest') $work $null
    Has 'a 120 KB legacy page: the page is there' $p.Out ('# Current state (base')
    if (-not $onWindows) { $p = Invoke-Child $hostExe @('-NoProfile', '-File', $toolPs, '-C', (Join-Path $work 'link'), 'digest') $work $null; Same 'a link in place of a page is not followed' $false ($p.Out.Contains('a secret file')) }

    # ------------------------------------------------------------------------------------------
    Write-Host '== t_ps_review_shapes'
    # what each must print is the bash suite's to say; here the twins agree on it, in every variant that shows it
    foreach ($d in @('copy/main', 'copy/wt', 'pushed/main', 'left/main', 'long/main', 'long/wt', 'long/none', 'fin/main', 'fin/other', 'fin/at', 'active/main', 'active/three', 'active/four', 'done/main', 'done/two', 'odd/super/sub', 'odd/sep', 'odd/one', 'conflict/main', 'moved/wt', 'moved/main', 'after/main', 'after/plan', 'after/sum', 'paste/main', 'paste/my work tree', 'paste/meta', 'paste/theirs', 'paste/who', 'page/r1/main', 'page/r2/main', 'page/r3/main', 'page/r4/main', 'page/r5/main', 'page/r6/main', 'page/r7/main', 'page/r8/main', 'page/r9/main')) {
        $p = Compare-Digest ('digest @ ' + $d) (Join-Path $work ('fx/' + $d)) @() $null
        if (-not ($p.Out -cmatch ('-- end of wiki digest \([0-9]+ B; cut: [0-9]+ sections\) --' + $LF + '\z'))) { Bad ('...' + $d + ' ends with the last line') }
        if ($d -ceq 'copy/main') { Has 'a pushed copy never speaks, and is listed last' $p.Out ('2026-10-13-planted ' + [char]0x00B7 + ' pushed copy only (origin/chore/deps), unauthenticated'); Same '...nor its rules' $false ($p.Out.Contains('waived')) }
        if ($d -ceq 'pushed/main') { Has 'a pushed branch checked out nowhere: the local copy speaks' $p.Out 'Then read it first: git show heads/feat/p:'; Same '...' $false ($p.Out.Contains('waived')) }
        if ($d -ceq 'left/main') { Has 'a leftover branch of a merged PR does not beat the newer copy' $p.Out 'later on the base' }
        if ($d -ceq 'long/main') { Has 'no command that reads the base''s older copy' $p.Out ' in force, in the record named above'; Same '...' $false ($p.Out.Contains(' --rules')) }
        if ($d -ceq 'fin/main') { Has 'a finished task fetched, not pulled: git pull first' $p.Out ('if finished, offer git pull, then task close 2026-12-05-z' + $LF) }
        if ($d -ceq 'active/three') { Has 'this branch''s line first, whole' $p.Out ('- **@dev-one** (feature/three): IN PROGRESS: / done: parser / next: writer' + $LF) }
        if ($d -ceq 'moved/wt') { Has 'a loss in a merge git leaves out of a range and a path' $p.Out 'lost R3 in ' }
        if ($d -ceq 'paste/who') { Same 'every author but user is unconfirmed' 5 ([regex]::Matches($p.Out, '\[unconfirmed: binds only once the user agrees; then task confirm R[0-9]+\]').Count) }
    }
    # an unconfirmed rule of a finished task names no command; a directory where the page's copy goes
    $f = Join-Path $work 'fx/fin/at/docs/second-brain/wiki/_tasks/2026-12-06-at.md'; $keep = [IO.File]::ReadAllText($f, $utf8); $dt = [string][char]0x00B7
    Write-Text $f ($keep.Replace($LF + '## Task Ground Rules' + $LF, $LF + '## Task Ground Rules' + $LF + "- R7 $dt 2026-12-06 $dt agent $dt inferred at the end" + $LF))
    $p = Compare-Digest 'an unconfirmed rule of a finished task' (Join-Path $work 'fx/fin/main') @() $null; Has '...marked, no command' $p.Out ('inferred at the end [unconfirmed: binds only once the user agrees]' + $LF)
    Write-Text $f $keep
    $x = Join-Path $work 'fx/fin/main/.sumela/.wiki/digest.md'; [IO.File]::Delete($x); [void][IO.Directory]::CreateDirectory($x)
    $p = Compare-Digest 'a directory where the copy goes' (Join-Path $work 'fx/fin/main') @() $null; Has '...said' $p.Err 'digest.md: it is a directory'
    Same '...nothing is left in it or beside it' 0 (@([IO.Directory]::GetFileSystemEntries($x)).Count + @([IO.Directory]::GetFiles((Split-Path -Parent $x), '*sumela-tmp*')).Count)
    [IO.Directory]::Delete($x)
    # two local copies with one Continue Point line and one update: the other one named, no command that would mark it
    $m = Join-Path $work 'tie/main'; $k = '2026-10-05-tie'
    $r = Invoke-BashText (('REPO_ROOT="{0}"; . "$REPO_ROOT/tests/lib/wiki-fixture.sh"; . "$REPO_ROOT/tests/lib/wiki-digest-fixture.sh"; T="$(date -u +%Y-%m-%d)"; W0="{1}"; wdf_repo "$W0/tie" || exit 1; M="$W0/tie/main"' + $LF +
        'wdf_record "$M" 2026-10-05-tie dev-one active task/tie "$T" 1 0; wdf_commit "$M" r; git -C "$M" worktree add -q -b task/tie "$W0/tie/wt" main; wdf_touch_rule "$(wdf_file "$W0/tie/wt" 2026-10-05-tie)" R5 "$T" "in the worktree"; wdf_touch_rule "$(wdf_file "$M" 2026-10-05-tie)" R4 "$T" "on the base"').Replace('{0}', (P $repoRoot)).Replace('{1}', (P $work)))
    if ($r.Code -ne 0) { Bad ('the tie fixture: ' + $r.Out + $r.Err) }
    else { $p = Compare-Digest 'a full tie of two local copies' $m @() $null; Has '...the live copy speaks' $p.Out 'in the worktree'; Has '...the other one named, no command' $p.Out ('(copies: another one differs, on main and 1 more)' + $LF) }
    # what a run killed outright left in the temporary directory: gone after two days, a recent one stays
    $td = Join-Path $work 'sweep'; foreach ($n in @('sumela-wiki.abcdefgh.old', 'sumela-wiki.abcdefgh.new', 'sumela-wiki.projects.old', 'sumela-wiki.old-notes')) { [void][IO.Directory]::CreateDirectory((Join-Path $td $n)); if ($n -clike '*abcdefgh*') { Write-Text (Join-Path $td ($n + '/.sumela-wiki-run')) ($script:WikiRTMark + $LF) }; if ($n -cne 'sumela-wiki.abcdefgh.new') { [IO.Directory]::SetLastWriteTimeUtc((Join-Path $td $n), [DateTime]::UtcNow.AddDays(-3)) } }
    $p = Invoke-Child $hostExe @('-NoProfile', '-File', $toolPs, '-C', (Join-Path $work 'fx/fin/main'), 'digest') $work @{ TMPDIR = $td; TEMP = $td; TMP = $td }
    $left = @([IO.Directory]::GetDirectories($td, 'sumela-*') | ForEach-Object { [IO.Path]::GetFileName($_) }); [Array]::Sort($left, [StringComparer]::Ordinal)
    Same 'a killed run''s temporary directory goes; a recent one, one without a run''s mark and another name stay' '0|sumela-wiki.abcdefgh.new sumela-wiki.old-notes sumela-wiki.projects.old' ([string]$p.Code + '|' + [string]::Join(' ', $left))
    # a Windows-only step ("#@ platform: windows"): counted on Windows alone, by both twins
    $x = Join-Path $work 'fx/fin/main'; [void][IO.Directory]::CreateDirectory((Join-Path $x 'scripts/sumela-migrations')); Write-Text (Join-Path $x '.sumela/VERSION') ('0.20.1' + $LF)
    $s = ''; foreach ($n in @('1', '2')) { $s += '```sumela-step' + $LF + 'id: 0.20.1-0' + $n + $LF; if ($n -ceq '1') { $s += '#@ platform: windows' + $LF }; $s += 'scope: developer' + $LF + '```' + $LF }
    foreach ($nl in @($LF, "`r`n")) {
        Write-Text (Join-Path $x 'scripts/sumela-migrations/0.20.1.md') ($s.Replace($LF, $nl))
        $e = $null; if (-not $onWindows) { $e = @{ OSTYPE = 'msys'; OS = 'Windows_NT'; LOCALAPPDATA = (Join-Path $work ('lad' + $nl.Length)) } }
        $p = Compare-Digest 'a Windows-only step, on Windows' $x @() $e; Has '...counted' $p.Out ': 2 setup steps for you'
        if (-not $onWindows) { $p = Compare-Digest 'a Windows-only step, elsewhere' $x @() $null; Has '...not counted' $p.Out ': 1 setup step for you' }
    }
    foreach ($d in @('copy/main', 'copy/wt', 'pushed/main', 'left/main', 'long/main', 'fin/main', 'fin/other', 'done/main', 'paste/main')) { [void](Compare-Digest ('digest --wip @ ' + $d) (Join-Path $work ('fx/' + $d)) @('--wip') $null) }
    foreach ($d in @('odd/one', 'copy/main', 'paste/theirs')) { [void](Compare-Digest ('digest --branch --if-record @ ' + $d) (Join-Path $work ('fx/' + $d)) @('--branch', '--if-record') $null) }
    foreach ($v in @(@(), @('--branch'))) { $p = Compare-Digest ('digest ' + [string]::Join(' ', $v) + ' in a repository git refuses') (Join-Path $work 'rich/wt') $v @{ GIT_TEST_ASSUME_DIFFERENT_OWNER = '1' }; Same '...exit 1, nothing on stdout' '1|' ([string]$p.Code + '|' + $p.Out) }
    $x = tgit -C (Join-Path $work 'rich/wt') rev-parse --path-format=absolute --git-path sumela-wiki
    [void][IO.Directory]::CreateDirectory($x); Write-Text (Join-Path $x 'lint-last.tsv') ("sumela-lint`t1`t2026-10-20T10:00:00Z`t28`tW04=1 W12=1 W16=1 W21=12 W23=12 W25=1`tlint: 28 findings (W21 12, W23 12, W04 1, +3 codes)" + $LF)
    $p = Compare-Digest 'the last lint run' (Join-Path $work 'rich/wt') @() $null; Has '...its summary and day' $p.Out '; lint 28 findings (W21 12, W23 12, W04 1, +3 codes) 2026-10-20'

    # ------------------------------------------------------------------------------------------
    Write-Host '== t_ps_contract_lines'
    $prompt = [IO.File]::ReadAllText((Join-Path $repoRoot '.sumela/sumela-prompt.md'), $utf8)
    $m = [regex]::Match($prompt, '(?m)^    PowerShell:      `powershell ([^`]+)`')
    $q = [regex]::Match($prompt, '(?m)^    PowerShell: `(\$b=[^`]+)`')
    Same 'the contract has both lines' $true ($m.Success -and $q.Success)
    $d = Join-Path $work 'kon/main'
    $p = Invoke-Child $hostExe $m.Groups[1].Value.Split([char]32) $d $null
    Same 'the digest line: exit 0' '0|' ([string]$p.Code + '|' + $p.Err)
    Has '...the whole page' $p.Out ($LF + '-- end of wiki digest (')
    $p = Invoke-Child $hostExe @('-NoProfile', '-Command', $q.Groups[1].Value) $d $null
    Same 'the fallback line: nothing on stderr' '' $p.Err
    Has '...current state' $p.Out '- kon'
    Has '...and the record of the branch' (P $p.Out) '_tasks/2026-10-10-kon.md'

    # ------------------------------------------------------------------------------------------
    Write-Host '== t_ps_notices_shared'
    $e = Get-StateEnv 'shared'
    $d = Join-Path $work 'rich/main'
    $s = Invoke-Child $bash @((P $toolSh), '-C', $d, 'digest') $work $e
    Has 'bash shows a notice' $s.Out '1 self-improvement signal pending'
    $p = Invoke-Child $hostExe @('-NoProfile', '-File', $toolPs, '-C', $d, 'digest') $work $e
    Same '...PowerShell does not repeat it' $false ($p.Out.Contains('1 self-improvement signal pending'))
    $p = Invoke-Child $hostExe @('-NoProfile', '-File', $toolPs, '-C', (Join-Path $work 'over/main'), 'digest') $work $e
    Has 'PowerShell shows one' $p.Out 'over its 3,000 B budget (W01)'
    $s = Invoke-Child $bash @((P $toolSh), '-C', (Join-Path $work 'over/main'), 'digest') $work $e
    Same '...bash does not repeat it' $false ($s.Out.Contains('over its 3,000 B budget (W01)'))

    # ------------------------------------------------------------------------------------------
    Write-Host '== t_ps_integrity'
    $d = Join-Path $work 'loss/main'
    $cache = Join-Path (tgit -C $d rev-parse --path-format=absolute --git-path sumela-wiki) 'digest-integrity.tsv'
    $run = { param([string]$which) if ($which -ceq 'ps') { return (Invoke-Child $hostExe @('-NoProfile', '-File', $toolPs, '-C', $d, 'digest') $work $null) }; return (Invoke-Child $bash @((P $toolSh), '-C', $d, 'digest') $work $null) }
    [IO.File]::Delete($cache)
    $p = & $run 'ps'; Has 'a cold cache: PowerShell finds the loss' $p.Out '- record 2026-10-10-merged lost R3 in '
    $good = [IO.File]::ReadAllText($cache, $utf8)
    $s = & $run 'sh'; Has '...bash reads the cache it left' $s.Out '- record 2026-10-10-merged lost R3 in '
    foreach ($bad in @('garbage', $good.Replace("I`t", "X`t"), ($good + "I`tx" + $LF), '')) {
        Write-Text $cache $bad; $p = & $run 'ps'; Has 'a damaged cache counts as none: the loss is found again' $p.Out '- record 2026-10-10-merged lost R3 in '
        if ($p.Err) { Bad ('...nothing on stderr: ' + $p.Err) }
    }
    $r = Invoke-Child $bash @((P $toolSh), '-C', $d, 'task', 'merge', '--repair', '2026-10-10-merged') $work $null
    $p = & $run 'ps'; Same 'repaired here: the notice goes' '0|False' ([string]$r.Code + '|' + $p.Out.Contains('lost R3')); Has '...Health: ok' $p.Out 'Health: records ok'
    [void](tgit -C $d checkout -q -- docs/second-brain/wiki/_tasks)
    $p = & $run 'ps'; Has 'the repair thrown away: the notice is back' $p.Out '- record 2026-10-10-merged lost R3 in '
    # a new worktree starts from the main one's caches; what PowerShell writes there is what bash writes
    [void](tgit -C $d worktree add -q -b fresh/one (Join-Path $work 'loss/fresh'))
    $d = Join-Path $work 'loss/fresh'; $own = tgit -C $d rev-parse --path-format=absolute --git-path sumela-wiki
    $p = & $run 'ps'; Has 'a new worktree: the loss is told' $p.Out '- record 2026-10-10-merged lost R3 in '
    foreach ($n in @('team-cache.tsv', 'team-stat.tsv', 'digest-integrity.tsv')) { Same ('...it has its own ' + $n) $true ([IO.File]::Exists((Join-Path $own $n))) }
    $s = & $run 'sh'; Same '...bash prints the same page from them' $p.Out $s.Out

    # ------------------------------------------------------------------------------------------
    Write-Host '== t_ps_usage_and_failure'
    foreach ($a in @(@('--bogus'), @('--branch', '--wip'), @('--if-record'), @('x'))) { $p = Compare-Digest ('digest ' + [string]::Join(' ', $a)) (Join-Path $work 'rich/wt') $a $null; Same '...exit 2, nothing on stdout' '2|' ([string]$p.Code + '|' + $p.Out) }
    if ($onWindows) { Skip 'a failing git (the wrapper is a POSIX sh script)' }
    else {
        $gf = Join-Path $work 'gfail'; [void][IO.Directory]::CreateDirectory($gf)
        $realGit = (Get-Command git -CommandType Application | Select-Object -First 1).Source
        Write-Text (Join-Path $gf 'git') ('#!/bin/sh' + $LF + 'for a in "$@"; do [ "$a" = for-each-ref ] && { echo "fatal: simulated failure" >&2; exit 128; }; done' + $LF + 'exec "' + $realGit + '" "$@"' + $LF)
        [void](Invoke-BashText ('chmod +x "' + (P (Join-Path $gf 'git')) + '"'))
        $p = Compare-Digest 'git for-each-ref fails' (Join-Path $work 'rich/wt') @() @{ PATH = $gf + [IO.Path]::PathSeparator + $env:PATH }
        Same '...exit 1, nothing on stdout (so no last line)' '1|' ([string]$p.Code + '|' + $p.Out)
        Has '...one line says the digest failed' $p.Err 'sumela-wiki: digest failed to run ('
        # the integrity check alone fails: the page, and the Health line says so
        Write-Text (Join-Path $gf 'git') ('#!/bin/sh' + $LF + 'for a in "$@"; do [ "$a" = --full-history ] && { echo "fatal: simulated failure" >&2; exit 128; }; done' + $LF + 'exec "' + $realGit + '" "$@"' + $LF)
        $d = Join-Path $work 'losses/main'; [IO.File]::Delete((Join-Path (tgit -C $d rev-parse --path-format=absolute --git-path sumela-wiki) 'digest-integrity.tsv'))
        $p = Compare-Digest 'the integrity check fails' $d @() @{ PATH = $gf + [IO.Path]::PathSeparator + $env:PATH }
        Has '...the page, saying so' $p.Out 'Health: records: the check failed (task verify-merge --unrepaired)'
        Same '...never that the digest failed' $false ($p.Err.Contains('digest failed to run'))
    }

    Write-Host '== t_ps_a_fifo_is_no_file'
    # reading one never ends: each run is ended after 60 s, and both twins must print the same
    $d = P (Join-Path $work 'legacy/new'); $perl = Get-Command perl -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($onWindows -or -not $perl) { Skip 'no FIFO or no perl here' }
    else {
        $k = 'cd "' + $d + '" && w=docs/second-brain/wiki && s=$(ls -d "$w/session-summaries" docs/second-brain/artifacts/summaries 2> /dev/null | head -1) && mkdir -p $w/_team/dev-one $w/_improvement-queue docs/second-brain/raw_sources docs/second-brain/artifacts/plans && for f in $w/_tasks/2026-10-06-pipe.md $w/_team/dev-one/pipe.md $w/_improvement-queue/IMP-pipe.md docs/second-brain/raw_sources/pipe.txt docs/second-brain/artifacts/plans/2026-10-06-pipe.md ${s:+"$s/2026-10-06-pipe.md"}; do '
        $r = Invoke-BashText ($k + 'mkfifo "$f" || exit 1; done')
        if ($r.Code -ne 0) { Bad ('making the FIFOs: ' + $r.Err) }
        foreach ($c in @(@('digest'), @('digest', '--branch'), @('task', 'list'), @('team', 'show'))) {
            $script:RunN++; $a = @('-e', 'alarm 60; exec @ARGV')
            $s = Invoke-Child $perl.Source ($a + @($bash, (P $toolSh), '-C', $d) + $c) $work (Get-StateEnv ('s' + $script:RunN))
            $p = Invoke-Child $perl.Source ($a + @($hostExe, '-NoProfile', '-File', $toolPs, '-C', $d) + $c) $work (Get-StateEnv ('p' + $script:RunN))
            Same ('' + [string]::Join(' ', $c) + ' beside FIFOs named like records, pages and sources: both twins answer') '0 0' ([string]$s.Code + ' ' + $p.Code)
            if (-not ([string]::Equals($s.Out, $p.Out, [StringComparison]::Ordinal))) { Bad ('...the same bytes' + (Format-TwinDiff $s $p)) } else { Ok '...the same bytes' }
        }
        [void](Invoke-BashText ($k + 'rm -f "$f"; done'))
    }

    Write-Host '== t_ps_copy'
    $d = Join-Path $work 'rich/wt'; $f = Join-Path $d '.sumela/.wiki/digest.md'; if ([IO.File]::Exists($f)) { [IO.File]::Delete($f) }
    $p = Invoke-Child $hostExe @('-NoProfile', '-File', $toolPs, '-C', $d, 'digest') $work $null
    Same 'the page is copied to .sumela/.wiki/digest.md' $p.Out ([IO.File]::ReadAllText($f, $utf8))

    # ------------------------------------------------------------------------------------------
    $gw = Join-Path $work 'gw'; $gl = Join-Path $work 'git.log'
    if (-not $onWindows) {
        [void][IO.Directory]::CreateDirectory($gw)
        Write-Text (Join-Path $gw 'git') ('#!/bin/sh' + $LF + 'printf "%s\n" "$*" >> "$GITLOG"' + $LF + 'exec "' + (Get-Command git -CommandType Application | Select-Object -First 1).Source + '" "$@"' + $LF)
        [void](Invoke-BashText ('chmod +x "' + (P (Join-Path $gw 'git')) + '"'))
    }
    function Measure-Digest([string]$label, [string]$dir, [int]$lim, [string[]]$argList) {
        $a = @('-NoProfile', '-File', $toolPs, '-C', $dir, 'digest') + @($argList)
        $first = [Diagnostics.Stopwatch]::StartNew(); [void](Invoke-Child $hostExe $a $work $null); $tf = $first.ElapsedMilliseconds
        # the machine's own pace, measured between the runs: an empty PowerShell takes about 150 ms where the
        # limits were set; up to 250 ms (a throttled laptop) they grow by that ratio, beyond that (a busy
        # machine, a CI runner) a time proves nothing: it is printed, not judged. The git calls always are
        $best = 999999; $start = 999999
        for ($k = 0; $k -lt 3; $k++) {
            $t0 = [Diagnostics.Stopwatch]::StartNew(); [void](Invoke-Child $hostExe @('-NoProfile', '-Command', '1') $work $null); if ($t0.ElapsedMilliseconds -lt $start) { $start = $t0.ElapsedMilliseconds }
            $t0 = [Diagnostics.Stopwatch]::StartNew(); [void](Invoke-Child $hostExe $a $work $null); if ($t0.ElapsedMilliseconds -lt $best) { $best = $t0.ElapsedMilliseconds }
        }
        $eff = [int]($lim * $timeFactor * [Math]::Max(1.0, $start / 150.0))
        if ($start -gt 250) { Skip "${label}: this machine is too busy or too slow to judge $lim ms ($best ms; an empty start $start ms)" }
        elseif ($best -le $eff) { Ok "${label}: within $lim ms at this machine's pace ($eff ms), best of 3 ($best ms; an empty start $start ms)" } else { Bad "${label}: within $lim ms at this machine's pace ($eff ms), best of 3 ($best ms; an empty start $start ms)" }
        $n = 'not counted on Windows'
        if (-not $onWindows) {
            Write-Text $gl ''; [void](Invoke-Child $hostExe $a $work @{ PATH = $gw + [IO.Path]::PathSeparator + $env:PATH; GITLOG = $gl })
            $n = @([IO.File]::ReadAllLines($gl)).Count
            if ($n -le 25) { Ok "...git calls ($n)" } else { Bad "...git calls ($n, more than 25)" }
        }
        Write-Host "  time  ${label}: $best ms (the first run $tf ms), git calls: $n"
    }
    Write-Host '== t_ps_no_module_loaded'
    # the first cmdlet of the Utility or Management module (New-Object, Get-Location) loads it: 0.1 s and more
    if ($PSVersionTable.PSEdition -ceq 'Desktop') { Skip 'which modules a run loads (Windows PowerShell loads its own)' }
    else {
        $q1 = $toolPs.Replace("'", "''"); $q2 = (Join-Path $work 'rich/wt').Replace("'", "''")
        foreach ($c in @('digest', 'digest --branch', 'task show', 'team show', 'bases --show', 'search parser', 'catalog summaries')) {
            $q = "`$null = & '$q1' -C '$q2' $c; [Console]::Error.Write('[' + [string]::Join(',', @((Get-Module).Name)) + ']')"
            $p = Invoke-Child $hostExe @('-NoProfile', '-Command', $q) $work $null
            Same ($c + ': no module is loaded') '[]' $p.Err.Substring([Math]::Max(0, $p.Err.LastIndexOf([char]'[')))
        }
    }

    # ------------------------------------------------------------------------------------------
    Write-Host '== t_ps_runtime_under_2s'
    Measure-Digest 'digest, 20 refs, a task branch' (Join-Path $work 't20/wt') 2000 @()
    Measure-Digest 'digest, 20 refs, the base checkout' (Join-Path $work 't20/main') 2000 @()
    Measure-Digest 'digest --branch, 20 refs' (Join-Path $work 't20/wt') 1500 @('--branch')
    Write-Host '== t_ps_scale_runtime_under_2s'
    if ($env:SKIP_SCALE) { Skip 'SKIP_SCALE is set' }
    else {
        $r = Invoke-BashText ('. "' + (P $repoRoot) + '/tests/lib/wiki-scale-fixture.sh"; . "' + (P $repoRoot) + '/tests/lib/wiki-digest-fixture.sh"; wsf_build "' + $w + '/wsf" > "' + $w + '/wsf.log" 2>&1 && wdf_scale "$WSF_MAIN" "' + $w + '/wsf"')
        if ($r.Code -ne 0) { Bad ('building the scale fixture: ' + $r.Out + $r.Err) }
        else {
            [void](Compare-Digest 'digest, scale, a task branch' (Join-Path $work 'wsf/wt-01') @() $null)
            [void](Compare-Digest 'digest, scale, the base checkout' (Join-Path $work 'wsf/main') @() $null)
            Measure-Digest 'digest, scale, a task branch' (Join-Path $work 'wsf/wt-01') 2000 @()
            Measure-Digest 'digest, scale, the base checkout' (Join-Path $work 'wsf/main') 2000 @()
            Measure-Digest 'digest --branch --if-record, scale (the checkout hook)' (Join-Path $work 'wsf/wt-01') 1500 @('--branch', '--if-record')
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
Write-Host "test_wiki_digest.ps1: $($script:pass) passed, $($script:fail) failed"
if ($script:fail -gt 0) { exit 1 }
exit 0
