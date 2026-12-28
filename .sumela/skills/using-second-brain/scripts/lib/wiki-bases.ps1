# lib/wiki-bases.ps1 - sumela-wiki.ps1 bases (R1-17), twin of lib/wiki-bases.sh, which documents
# the subcommand and the helpers in full. Dot-sourced by the dispatcher for `bases`; --show and
# --detect are full twins (the same lines, byte for byte, the same notices and exit codes);
# --write changes the repository's config, so it runs sumela-wiki.sh through Git Bash
# (Get-GitBash; never bash from PATH on Windows) [RU-I9], as every subcommand that changes
# something does. Keep this file ASCII-only.
#
# Shared ref helpers, the twins of wiki-bases.sh's (R1-18, R1-19 and R1-20 call these):
#   Load: at the top level of a module file (never inside a function: functions dot-sourced
#   there vanish when it returns):
#       . ([IO.Path]::Combine($script:WikiToolDir, 'lib/wiki-bases.ps1'))
#   Loading defines functions and, the first time only, the variables below; it runs nothing.
#   Every git call goes through Invoke-WikiTopGit (or Invoke-WikiGitRaw below, the same git
#   setup with stdin and raw stdout bytes). None exits: each says why (Write-WikiErr) and
#   returns $false or $null when git fails.
#
#   Import-WikiBases          (wiki_bases_load) -> $true, or $false after saying why. Sets, once:
#       $script:WikiBaseRefs   [string[]] the bases in order, full refnames, symbolic refs
#                              resolved, each once (BASE_REFS)
#       $script:WikiBaseNames  [string[]] their names as configured or as the chain names them (BASE_NAMES)
#       $script:WikiFirstBase  the first of them, '' when none (FIRST_BASE)
#       $script:WikiBaseSource configured | fallback | none (BASE_SOURCE)
#       $script:WikiRemotes    [string[]] the configured remotes' names (WIKI_REMOTES)
#   Find-WikiHeadBase         (wiki_head_base_find) -> $true or $false. Sets $script:WikiHeadRef,
#                             WikiHeadOnBase, WikiHeadSelfBase, WikiHeadBase, WikiHeadBaseName,
#                             WikiHeadBaseHow and WikiHeadBaseCounts (HEAD_REF ... HEAD_BASE_COUNTS)
#   Get-WikiHeadBase          (wiki_head_base) -> the full refname, or $null when there is no base
#   Get-WikiCandidateRefs [-All]
#                             (wiki_candidate_refs [--all]) -> [string[]] full refnames (cached in
#                             $script:WikiCandidates; -All: $script:WikiCandidatesAll), or $null when
#                             git fails
#   Reset-WikiBases           (wiki_bases_reset) forgets what this run loaded
#   -All on the three readers below = --all in bash (every ref merged into no base)
#   Get-WikiCopySources <wiki-relative path> [-All]
#                             (wiki_copy_sources) -> [string[]] "worktree<TAB><path>" and
#                             "ref<TAB><refname>" lines, exactly as bash prints them; $null on failure
#   Get-WikiCopies <wiki-relative path> [-All]
#                             (wiki_copies_framed) -> one object per copy, in the same order:
#                             Kind ('worktree' or 'ref'), Where (the absolute path or the refname)
#                             and Lines ([string[]], the copy's lines as bash frames them, NUL read
#                             as U+0001); $null on failure
#   Get-WikiAllCopies <wiki-relative path> [-All] [-Distinct]
#                             (wiki_all_copies [--distinct] [--all]) -> [string[]] every line of every
#                             copy, in the same order (-Distinct: a ref blob returned already is left
#                             out); $null on failure
#   Invoke-WikiGitRaw <args> [<stdin text>]
#                             git at $WikiTop as Invoke-WikiTopGit runs it, with <stdin text> (UTF-8)
#                             on stdin; returns ExitCode, Out (stdout, [byte[]]) and Err (stderr lines)

if (-not ($null -ne $ExecutionContext.SessionState.PSVariable.Get('script:WikiBasesLib'))) {
    $script:WikiBasesLib = $true
    $script:WikiBasesLoaded = $false
    $script:WikiBaseRefs = [string[]]@()
    $script:WikiBaseNames = [string[]]@()
    $script:WikiBaseTrees = [string[]]@()
    $script:WikiFirstBase = ''
    $script:WikiBaseSource = ''
    $script:WikiRemotes = [string[]]@()
    $script:WikiPartial = $false
    $script:WikiBasesConfigured = ''
    $script:WikiBasesHaveConfig = $false
    $script:WikiBasesFallback = ''
    $script:WikiBasesSkipped = ''
    $script:WikiHeadDone = $false
    $script:WikiHeadRef = ''
    $script:WikiHeadOnBase = $false
    $script:WikiHeadSelfBase = ''
    $script:WikiHeadBase = ''
    $script:WikiHeadBaseName = ''
    $script:WikiHeadBaseHow = ''
    $script:WikiHeadBaseCounts = ''
    $script:WikiCandidatesDone = $false
    $script:WikiCandidates = [string[]]@()
    $script:WikiCandidateTrees = [string[]]@()
    $script:WikiCandidatesAllDone = $false
    $script:WikiCandidatesAll = [string[]]@()
    $script:WikiCandidateTreesAll = [string[]]@()
    $script:WikiAB = ''
    $script:WikiBasesRefMap = $null
    $script:WikiBasesDef = ''
    $script:WikiGitExe = $null
}

function Reset-WikiBases {
    # wiki_bases_reset: the next helper call reads git again (after this run made refs or commits)
    $script:WikiBasesLoaded = $false
    $script:WikiBaseRefs = [string[]]@(); $script:WikiBaseNames = [string[]]@(); $script:WikiBaseTrees = [string[]]@()
    $script:WikiFirstBase = ''; $script:WikiBaseSource = ''; $script:WikiRemotes = [string[]]@(); $script:WikiPartial = $false
    $script:WikiBasesConfigured = ''; $script:WikiBasesHaveConfig = $false; $script:WikiBasesFallback = ''; $script:WikiBasesSkipped = ''
    $script:WikiHeadDone = $false; $script:WikiHeadRef = ''; $script:WikiHeadOnBase = $false; $script:WikiHeadSelfBase = ''
    $script:WikiHeadBase = ''; $script:WikiHeadBaseName = ''; $script:WikiHeadBaseHow = ''; $script:WikiHeadBaseCounts = ''
    $script:WikiCandidatesDone = $false; $script:WikiCandidates = [string[]]@(); $script:WikiCandidateTrees = [string[]]@()
    $script:WikiCandidatesAllDone = $false; $script:WikiCandidatesAll = [string[]]@(); $script:WikiCandidateTreesAll = [string[]]@()
    $script:WikiAB = ''
}

# --- git with stdin and raw output -------------------------------------------------------------

function ConvertTo-WikiArgText([string]$Value) {
    # One argument, quoted by the rule Windows programs use to split a command line (only where
    # ProcessStartInfo.ArgumentList is missing: Windows PowerShell 5.1).
    if ($Value.Length -gt 0 -and $Value.IndexOfAny([char[]]" `t`n`v`"") -lt 0) { return $Value }
    $sb = [System.Text.StringBuilder]::new()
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

function Invoke-WikiGitRaw([string[]]$GitArgs, [string]$InputText, [switch]$KeepIndex) {
    # git -C $WikiTop with Invoke-WikiTopGit's settings (a hook's GIT_* and GIT_CONFIG cleared,
    # literal pathspecs, no lazy fetch, hooks and the fsmonitor off, core.quotepath=off);
    # $InputText as UTF-8 on stdin; stdout kept as bytes, so a blob's size counts what git sent.
    # -KeepIndex leaves a hook's GIT_INDEX_FILE in place (lint --staged judges the index it names).
    return (Receive-WikiGitRaw (Start-WikiGitRaw $GitArgs $InputText -KeepIndex:$KeepIndex))
}

function Start-WikiGitRaw([string[]]$GitArgs, [string]$InputText, [switch]$KeepIndex) {
    # Invoke-WikiGitRaw's call, started: other work goes on until Receive-WikiGitRaw takes its result
    if (-not (Initialize-WikiWorkTree)) { Exit-WikiInternal ('wiki_git: ' + (ConvertTo-WikiSafe $script:WikiRoot) + ' is not in a git work tree') }
    if ($null -eq $script:WikiGitExe) {
        $g = @(Get-Command git -CommandType Application -ErrorAction SilentlyContinue)
        if ($g.Count -eq 0) { return @{ Done = [pscustomobject]@{ ExitCode = 127; Out = [byte[]]@(); Err = [string[]]@('git is not on PATH') } } }
        $script:WikiGitExe = $g[0].Path
    }
    $gitArgv = @('-C', $script:WikiTop, '-c', 'core.quotepath=off', '-c', 'core.hooksPath=/dev/null/sumela-wiki-no-hooks', '-c', 'core.fsmonitor=false') + @($GitArgs)
    $psi = [System.Diagnostics.ProcessStartInfo]::new()
    $psi.FileName = $script:WikiGitExe
    if ($null -ne $psi.PSObject.Properties['ArgumentList']) { foreach ($x in $gitArgv) { $psi.ArgumentList.Add([string]$x) } }
    else { $psi.Arguments = [string]::Join(' ', @($gitArgv | ForEach-Object { ConvertTo-WikiArgText ([string]$_) })) }
    $psi.UseShellExecute = $false
    $psi.RedirectStandardInput = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.StandardErrorEncoding = $script:WikiUtf8
    $psi.WorkingDirectory = $ExecutionContext.SessionState.Path.CurrentFileSystemLocation.ProviderPath
    foreach ($n in @('GIT_DIR', 'GIT_WORK_TREE', 'GIT_COMMON_DIR', 'GIT_INDEX_FILE', 'GIT_PREFIX', 'GIT_CONFIG')) {
        if ($KeepIndex -and [string]::Equals($n, 'GIT_INDEX_FILE', $script:WikiOrd)) { continue }
        if ($psi.EnvironmentVariables.ContainsKey($n)) { $psi.EnvironmentVariables.Remove($n) }
    }
    $psi.EnvironmentVariables['GIT_LITERAL_PATHSPECS'] = '1'
    $psi.EnvironmentVariables['GIT_NO_LAZY_FETCH'] = '1'
    # [R1-17 review] On .NET Framework (Windows PowerShell 5.1) Process.Start wraps stdin in a
    # StreamWriter of Console.InputEncoding with AutoFlush on, which writes that encoding's
    # preamble at once: under chcp 65001, a BOM that git would read as the first bytes of the
    # first input line. The bytes below go to the base stream, so only that preamble matters:
    # the console's input encoding is UTF-8 without BOM while the process starts, then restored.
    # A host without a console may refuse the setter; then nothing changes.
    $savedIn = $null
    try { $savedIn = [Console]::InputEncoding; [Console]::InputEncoding = $script:WikiUtf8 } catch { $savedIn = $null }
    try {
        try { $p = [Diagnostics.Process]::Start($psi) }
        catch { return @{ Done = [pscustomobject]@{ ExitCode = 127; Out = [byte[]]@(); Err = [string[]]@([string]$_.Exception.Message) } } }
    } finally {
        if ($null -ne $savedIn) { try { [Console]::InputEncoding = $savedIn } catch { } }
    }
    $ms = [IO.MemoryStream]::new()
    $h = @{ Done = $null; P = $p; Ms = $ms; Copy = $p.StandardOutput.BaseStream.CopyToAsync($ms); Err = $p.StandardError.ReadToEndAsync() }
    try {
        if ($InputText) {
            $b = $script:WikiUtf8.GetBytes($InputText)
            $p.StandardInput.BaseStream.Write($b, 0, $b.Length)
            $p.StandardInput.BaseStream.Flush()
        }
    } catch [IO.IOException] { }          # git stopped reading: its exit code and stderr say why
    try { $p.StandardInput.Close() } catch { }
    return $h
}

function Receive-WikiGitRaw($H) {
    if ($null -ne $H.Done) { return $H.Done }
    $p = $H.P; $ms = $H.Ms
    try {
        $p.WaitForExit()
        $H.Copy.Wait()
        $errText = [string]$H.Err.Result
        $errLines = [System.Collections.Generic.List[string]]::new()
        foreach ($l in $errText.Split([char]10)) { $t = $l.TrimEnd([char]13); if ($t.Length -gt 0) { $errLines.Add($t) } }
        return [pscustomobject]@{ ExitCode = $p.ExitCode; Out = $ms.ToArray(); Err = $errLines.ToArray() }
    } finally { $p.Dispose() }
}

function Invoke-WikiBasesGit([string[]]$GitArgs) {
    # Invoke-WikiTopGit, git's own stderr shown as bash shows it
    $r = Invoke-WikiTopGit $GitArgs
    if (@($r.Err).Count -gt 0) { Write-WikiGitErr $r }
    return $r
}

function Get-WikiTextLines([string]$Text) {
    # the lines of git's text output (LF-joined), no empty last line
    if ([string]::IsNullOrEmpty($Text)) { return ,([string[]]@()) }
    return ,([string[]]$Text.Split([char]10))
}

function Test-WikiOrdinalIn([string[]]$List, [string]$Item) {
    foreach ($x in @($List)) { if ([string]::Equals($x, $Item, $script:WikiOrd)) { return $true } }
    return $false
}

# --- Names and refs --------------------------------------------------------------------------------

function Test-WikiBaseName([string]$Name) {
    # _wiki_bases_name_ok
    if ($Name -cmatch '[\x00-\x1F\x7F ~^:?*\[\\]') { return $false }
    if ($Name -cmatch '\A(-.*|/.*|.*/|.*\.|.*\.lock|.*\.\..*|.*@\{.*|.*//.*|@)?\z') { return $false }
    return $true
}

function Read-WikiBasesRefs([string[]]$Names) {
    # _wiki_bases_refs: one for-each-ref; $script:WikiBasesRefMap: refname -> @(symbolic ref target, tree)
    $pats = [System.Collections.Generic.List[string]]::new()
    foreach ($n in @($Names)) {
        if ($n.StartsWith('refs/heads/', $script:WikiOrd) -or $n.StartsWith('refs/remotes/', $script:WikiOrd)) { $pats.Add($n) }
        elseif ($n.StartsWith('refs/', $script:WikiOrd)) { }
        elseif ($n.StartsWith('heads/', $script:WikiOrd) -or $n.StartsWith('remotes/', $script:WikiOrd)) {
            $pats.Add('refs/' + $n); $pats.Add('refs/heads/' + $n); $pats.Add('refs/remotes/' + $n); $pats.Add('refs/remotes/' + $n + '/HEAD')
        } else { $pats.Add('refs/heads/' + $n); $pats.Add('refs/remotes/' + $n); $pats.Add('refs/remotes/' + $n + '/HEAD') }
    }
    if ($script:WikiBasesDef) { $pats.Add('refs/heads/' + $script:WikiBasesDef) }
    foreach ($x in @('refs/remotes/origin/HEAD', 'refs/remotes/origin/main', 'refs/remotes/origin/master', 'refs/heads/main', 'refs/heads/master')) { $pats.Add($x) }
    $r = Invoke-WikiBasesGit (@('for-each-ref', '--format=%(refname)%09%(symref)%09%(tree)') + $pats.ToArray())
    if ($r.ExitCode -ne 0) { Write-WikiErr 'git for-each-ref failed (listing the bases)'; return $false }
    $map = [System.Collections.Generic.Dictionary[string,string[]]]::new([StringComparer]::Ordinal)
    foreach ($l in (Get-WikiTextLines $r.Out)) {
        $f = $l.Split([char]9)
        if ($f.Length -lt 3) { continue }
        $map[$f[0]] = [string[]]@($f[1], $f[2])
    }
    $script:WikiBasesRefMap = $map
    return $true
}

function Find-WikiBaseRef([string]$Name) {
    # _wiki_bases_lookup: $null, or Hit (the full refname, a symbolic ref resolved), Tree, First
    # (the ref git reads the name as) and Ambig (a second ref the short name also names, or '')
    if ($Name.StartsWith('refs/heads/', $script:WikiOrd) -or $Name.StartsWith('refs/remotes/', $script:WikiOrd)) { $c = @($Name) }
    elseif ($Name.StartsWith('refs/', $script:WikiOrd)) { return $null }
    elseif ($Name.StartsWith('heads/', $script:WikiOrd) -or $Name.StartsWith('remotes/', $script:WikiOrd)) { $c = @(('refs/' + $Name), ('refs/heads/' + $Name), ('refs/remotes/' + $Name), ('refs/remotes/' + $Name + '/HEAD')) }
    else { $c = @(('refs/heads/' + $Name), ('refs/remotes/' + $Name), ('refs/remotes/' + $Name + '/HEAD')) }
    $first = $null; $hit = $null; $tree = ''; $ambig = ''
    foreach ($x in $c) {
        if (-not $script:WikiBasesRefMap.ContainsKey($x)) { continue }
        $v = $script:WikiBasesRefMap[$x]
        if ($null -eq $first) {
            $first = $x; $tree = $v[1]
            if ($v[0]) { $hit = $v[0] } else { $hit = $x }
        } elseif ((-not $ambig) -and -not [string]::Equals($x, $first, $script:WikiOrd)) { $ambig = $x }
    }
    if ($null -eq $first) { return $null }
    return [pscustomobject]@{ Hit = $hit; Tree = $tree; First = $first; Ambig = $ambig }
}

function Get-WikiShortRef([string]$Ref) {
    if ($Ref.StartsWith('refs/remotes/', $script:WikiOrd)) { return $Ref.Substring(13) }
    if ($Ref.StartsWith('refs/heads/', $script:WikiOrd)) { return $Ref.Substring(11) }
    return $Ref
}

# --- Import-WikiBases ----------------------------------------------------------------------------

function Import-WikiBases {
    if ($script:WikiBasesLoaded) { return $true }
    if (-not (Initialize-WikiWorkTree)) { Write-WikiErr ('bases: ' + (ConvertTo-WikiSafe $script:WikiRoot) + ' is not in a git work tree'); return $false }
    $r = Invoke-WikiBasesGit @('config', '--show-scope', '--get-regexp', '^(sumela\.baserefs|init\.defaultbranch|remote\..+\.url|remote\..+\.promisor|extensions\.partialclone)$')
    if ($r.ExitCode -gt 1) { Write-WikiErr ('git config failed (exit ' + $r.ExitCode + ') reading sumela.baseRefs'); return $false }
    $script:WikiPartial = $false
    $script:WikiBasesConfigured = ''
    $script:WikiBasesHaveConfig = $false
    $remotes = [System.Collections.Generic.List[string]]::new()
    $def = ''
    foreach ($line in (Get-WikiTextLines $r.Out)) {
        if ($line.Length -eq 0) { continue }
        $t = $line.IndexOf([char]9)
        if ($t -lt 0) { $scope = $line; $rest = $line } else { $scope = $line.Substring(0, $t); $rest = $line.Substring($t + 1) }
        $s = $rest.IndexOf([char]32)
        if ($s -lt 0) { $key = $rest; $val = '' } else { $key = $rest.Substring(0, $s); $val = $rest.Substring($s + 1) }
        if ([string]::Equals($key, 'sumela.baserefs', $script:WikiOrd)) {
            if ([string]::Equals($scope, 'local', $script:WikiOrd)) { $script:WikiBasesConfigured = $val; $script:WikiBasesHaveConfig = $true }
        } elseif ([string]::Equals($key, 'init.defaultbranch', $script:WikiOrd)) { $def = $val }
        elseif ($key.StartsWith('remote.', $script:WikiOrd) -and $key.EndsWith('.url', $script:WikiOrd) -and ($key.Length -gt 11)) {
            $rn = $key.Substring(7, $key.Length - 11)
            if (-not (Test-WikiOrdinalIn $remotes.ToArray() $rn)) { $remotes.Add($rn) }
        } elseif ($key.StartsWith('remote.', $script:WikiOrd) -and $key.EndsWith('.promisor', $script:WikiOrd)) {
            if (Test-WikiOrdinalIn @('true', 'yes', 'on', '1', '') $val) { $script:WikiPartial = $true }
        } elseif ([string]::Equals($key, 'extensions.partialclone', $script:WikiOrd) -and $val) { $script:WikiPartial = $true }
    }
    $script:WikiRemotes = $remotes.ToArray()
    $script:WikiBasesDef = ''
    if ($def -and (Test-WikiBaseName $def) -and -not $def.StartsWith('refs/', $script:WikiOrd)) { $script:WikiBasesDef = $def }
    $names = [System.Collections.Generic.List[string]]::new()
    foreach ($n in $script:WikiBasesConfigured.Split([char[]]@([char]32, [char]9, [char]10, [char]13, [char]11, [char]12), [StringSplitOptions]::RemoveEmptyEntries)) {
        if (Test-WikiBaseName $n) { $names.Add($n) }
        else { Write-WikiNotice 'base-malformed' ('sumela.baseRefs holds ''' + (ConvertTo-WikiSafe $n) + ''', which cannot name a branch; it is skipped. bases --detect proposes a list; bases --write records one') }
    }
    if (-not (Read-WikiBasesRefs $names.ToArray())) { return $false }
    $refs = [System.Collections.Generic.List[string]]::new()
    $shown = [System.Collections.Generic.List[string]]::new()
    $trees = [System.Collections.Generic.List[string]]::new()
    $skipped = [System.Collections.Generic.List[string]]::new()
    $seen = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    foreach ($n in $names) {
        $hit = Find-WikiBaseRef $n
        if ($null -eq $hit) {
            $skipped.Add($n)
            Write-WikiNotice 'base-missing' ('sumela.baseRefs names ' + (ConvertTo-WikiSafe $n) + ', which is not a branch here (deleted, pruned, or not fetched yet); it is skipped. bases --detect proposes a new list; bases --write records it')
            continue
        }
        if ($hit.Ambig) {
            Write-WikiNotice 'base-ambiguous' ('sumela.baseRefs names ' + (ConvertTo-WikiSafe $n) + ', which is both ' + (ConvertTo-WikiSafe $hit.First) + ' and ' + (ConvertTo-WikiSafe $hit.Ambig) + '; ' + (ConvertTo-WikiSafe $hit.First) + ' is used, as git reads the name. Record the full name (bases --write ' + (ConvertTo-WikiSafe $hit.Ambig) + ' ...) or delete the other ref')
        }
        if ($seen.Contains($hit.Hit)) { continue }
        if ($refs.Count -ge 10) {
            $skipped.Add($n)
            Write-WikiNotice 'base-too-many' ('sumela.baseRefs names more than 10 bases; the first 10 are used and ' + (ConvertTo-WikiSafe $n) + ' is skipped')
            continue
        }
        [void]$seen.Add($hit.Hit)
        $refs.Add($hit.Hit); $shown.Add($n); $trees.Add($hit.Tree)
    }
    $script:WikiBasesSkipped = [string]::Join(' ', $skipped.ToArray())
    # The fallback chain
    $map = $script:WikiBasesRefMap
    $fbRef = $null; $fbName = $null; $fbTree = ''
    if ($map.ContainsKey('refs/remotes/origin/HEAD')) {
        $v = $map['refs/remotes/origin/HEAD']
        if ($v[0]) { $fb = 'origin/HEAD (= ' + (Get-WikiShortRef $v[0]) + ')'; $fbRef = $v[0] } else { $fb = 'origin/HEAD'; $fbRef = 'refs/remotes/origin/HEAD' }
        $fbName = 'origin/HEAD'; $fbTree = $v[1]
    } else {
        $q = Invoke-WikiBasesGit @('symbolic-ref', '-q', 'refs/remotes/origin/HEAD')
        if (($q.ExitCode -eq 0) -and ([string]$q.Out).Length -gt 0) {
            $fb = 'origin/HEAD (missing: it names ' + (Get-WikiShortRef ([string]$q.Out)) + ', which does not exist; git remote set-head origin -a sets it again)'
        } else { $fb = 'origin/HEAD (missing)' }
    }
    foreach ($c in @('main', 'master')) {
        $k = 'refs/remotes/origin/' + $c
        if ($map.ContainsKey($k)) {
            $fb += ', origin/' + $c
            if ($null -eq $fbRef) { $v = $map[$k]; if ($v[0]) { $fbRef = $v[0] } else { $fbRef = $k }; $fbName = 'origin/' + $c; $fbTree = $v[1] }
        } else { $fb += ', origin/' + $c + ' (missing)' }
    }
    $found = $null
    $locals = @()
    if ($script:WikiBasesDef) { $locals += $script:WikiBasesDef }
    $locals += @('main', 'master')
    foreach ($c in $locals) { if ($map.ContainsKey('refs/heads/' + $c)) { $found = $c; break } }
    if ($null -ne $found) {
        $fb += ', ' + $found + ' (the local default branch)'
        if ($null -eq $fbRef) { $fbRef = 'refs/heads/' + $found; $fbName = $found; $fbTree = $map['refs/heads/' + $found][1] }
    } else { $fb += ', the local default branch (missing)' }
    $script:WikiBasesFallback = $fb
    if ($refs.Count -gt 0) { $script:WikiBaseSource = 'configured' }
    elseif ($null -ne $fbRef) { $script:WikiBaseSource = 'fallback'; $refs.Add($fbRef); $shown.Add($fbName); $trees.Add($fbTree) }
    else { $script:WikiBaseSource = 'none' }
    $script:WikiBaseRefs = $refs.ToArray()
    $script:WikiBaseNames = $shown.ToArray()
    $script:WikiBaseTrees = $trees.ToArray()
    if ($refs.Count -gt 0) { $script:WikiFirstBase = $refs[0] } else { $script:WikiFirstBase = '' }
    $script:WikiBasesLoaded = $true
    return $true
}

function Get-WikiBaseNameOf([string]$Ref) {
    for ($i = 0; $i -lt $script:WikiBaseRefs.Length; $i++) {
        if ([string]::Equals($script:WikiBaseRefs[$i], $Ref, $script:WikiOrd)) { return $script:WikiBaseNames[$i] }
    }
    return (Get-WikiShortRef $Ref)
}

# --- The base chosen for HEAD ----------------------------------------------------------------------

function Find-WikiHeadBase {
    if ($script:WikiHeadDone) { return $true }
    if (-not (Import-WikiBases)) { return $false }
    $script:WikiHeadRef = ''; $script:WikiHeadOnBase = $false; $script:WikiHeadSelfBase = ''; $script:WikiHeadBase = ''
    $script:WikiHeadBaseName = ''; $script:WikiHeadBaseHow = 'none'; $script:WikiHeadBaseCounts = ''
    $r = Invoke-WikiTopGit @('symbolic-ref', '-q', 'HEAD')
    if ($r.ExitCode -eq 0) {
        if (@($r.Err).Count -gt 0) { Write-WikiGitErr $r }
        $h = [string]$r.Out
        if ($h.StartsWith('refs/heads/', $script:WikiOrd) -and $h.Length -gt 11) { $script:WikiHeadRef = $h }
    } elseif ($r.ExitCode -ne 1) { Write-WikiGitErr $r }
    if (-not $script:WikiFirstBase) { $script:WikiHeadDone = $true; return $true }
    $bases = $script:WikiBaseRefs
    $nb = $bases.Length
    # A base checkout: HEAD's branch is a base, or a base is <configured remote>/<that branch>.
    if ($script:WikiHeadRef) {
        $headRef = $script:WikiHeadRef
        $suffix = '/' + $headRef.Substring(11)
        foreach ($b in $bases) {
            if ([string]::Equals($b, $headRef, $script:WikiOrd)) { $script:WikiHeadSelfBase = $b; break }
            if ($b.StartsWith('refs/remotes/', $script:WikiOrd) -and $b.EndsWith($suffix, $script:WikiOrd) -and ($b.Length -gt 13 + $suffix.Length)) {
                $rem = $b.Substring(13, $b.Length - 13 - $suffix.Length)
                if (Test-WikiOrdinalIn $script:WikiRemotes $rem) { $script:WikiHeadSelfBase = $b; break }
            }
        }
    }
    if ($script:WikiHeadSelfBase) { $script:WikiHeadOnBase = $true }
    if (-not $script:WikiHeadRef) {
        $script:WikiHeadBase = $script:WikiFirstBase; $script:WikiHeadBaseHow = 'detached'
    } elseif ($script:WikiHeadOnBase) {
        $script:WikiHeadBase = $script:WikiFirstBase; $script:WikiHeadBaseHow = 'base-checkout'
    } elseif ($nb -eq 1) {
        $script:WikiHeadBase = $script:WikiFirstBase; $script:WikiHeadBaseHow = 'only'
    } else {
        $lines = [string[]]@()
        $ab = $false
        $unborn = $false
        if (-not [string]::Equals($script:WikiAB, 'no', $script:WikiOrd)) {
            $q = Invoke-WikiTopGit (@('for-each-ref', '--format=%(refname)%09%(ahead-behind:HEAD)') + $bases)
            if ($q.ExitCode -eq 0) { $script:WikiAB = 'yes'; $ab = $true; $lines = Get-WikiTextLines $q.Out }
        }
        if (-not $ab) {
            # The probe failed: git before 2.41, or a branch with no commit yet (then nothing is counted).
            $q = Invoke-WikiBasesGit @('rev-parse', '-q', '--verify', 'HEAD')
            if ($q.ExitCode -eq 0) { $script:WikiAB = 'no' } else { $unborn = $true }
        }
        if ($unborn) {
            $script:WikiHeadBase = $script:WikiFirstBase; $script:WikiHeadBaseHow = 'unborn'
        } else {
            $best = $null; $bestN = 0L; $bestA = 0L
            $counts = [System.Collections.Generic.List[string]]::new()
            foreach ($b in $bases) {
                $n = ''; $a = ''
                if ($ab) {
                    foreach ($l in $lines) {
                        $f = $l.Split([char]9)
                        if ([string]::Equals($f[0], $b, $script:WikiOrd) -and ($f.Length -ge 2)) {
                            $s = $f[$f.Length - 1]; $i = $s.IndexOf([char]32)
                            if ($i -ge 0) { $a = $s.Substring(0, $i); $n = $s.Substring($i + 1) }
                        }
                    }
                } else {
                    $q = Invoke-WikiBasesGit @('rev-list', '--left-right', '--count', ($b + '...HEAD'))
                    if ($q.ExitCode -eq 0) { $f = ([string]$q.Out).Split([char]9); if ($f.Length -eq 2) { $a = $f[0]; $n = $f[1] } }
                }
                if (-not ($n -cmatch '\A[0-9]+\z')) { $n = '?' }
                if (-not ($a -cmatch '\A[0-9]+\z')) { $a = '?' }
                $counts.Add((Get-WikiBaseNameOf $b) + ' ' + $n + '/' + $a)
                if ($n -ceq '?') { continue }
                $vn = [long]$n
                if ($a -ceq '?') { $va = 999999999L } else { $va = [long]$a }
                if (($null -eq $best) -or ($vn -lt $bestN) -or (($vn -eq $bestN) -and ($va -lt $bestA))) { $best = $b; $bestN = $vn; $bestA = $va }
            }
            $script:WikiHeadBaseCounts = [string]::Join(', ', $counts.ToArray())
            if ($null -ne $best) { $script:WikiHeadBase = $best; $script:WikiHeadBaseHow = 'nearest' }
            else { $script:WikiHeadBase = $script:WikiFirstBase; $script:WikiHeadBaseHow = 'uncounted' }
        }
    }
    $script:WikiHeadBaseName = Get-WikiBaseNameOf $script:WikiHeadBase
    $script:WikiHeadDone = $true
    return $true
}

function Get-WikiHeadBase {
    if (-not (Find-WikiHeadBase)) { return $null }
    if (-not $script:WikiHeadBase) { return $null }
    return $script:WikiHeadBase
}

# --- Candidate refs and the copies of a wiki file ------------------------------------------------------

function Get-WikiUnixNow {
    # seconds since 1970, from DateTime (.NET 4.5: no DateTimeOffset.ToUnixTimeSeconds)
    return [long][Math]::Floor(([DateTime]::UtcNow - ([DateTime]::new(1970, 1, 1, 0, 0, 0, ([DateTimeKind]::Utc)))).TotalSeconds)
}

function Get-WikiCandidateRefs([switch]$All) {
    # -All [R1-17 review 2]: every ref merged into no base (no date cut, no cap), cached apart
    if ($All) { if ($script:WikiCandidatesAllDone) { return ,$script:WikiCandidatesAll } }
    elseif ($script:WikiCandidatesDone) { return ,$script:WikiCandidates }
    if (-not (Import-WikiBases)) { return $null }
    $args2 = [System.Collections.Generic.List[string]]::new()
    foreach ($x in @('for-each-ref', '--sort=-committerdate', '--format=%(refname)%09%(committerdate:unix)%09%(symref)%09%(tree)')) { $args2.Add($x) }
    foreach ($b in $script:WikiBaseRefs) { $args2.Add('--no-merged=' + $b) }
    $args2.Add('refs/heads'); $args2.Add('refs/remotes')
    $r = Invoke-WikiBasesGit $args2.ToArray()
    if ($r.ExitCode -ne 0) { Write-WikiErr 'git for-each-ref failed (listing the refs merged into no base)'; return $null }
    $cut = (Get-WikiUnixNow) - 30 * 86400
    $out = [System.Collections.Generic.List[string]]::new()
    $trees = [System.Collections.Generic.List[string]]::new()
    $seen = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    for ($i = 0; $i -lt $script:WikiBaseRefs.Length; $i++) {
        if ($seen.Add($script:WikiBaseRefs[$i])) { $out.Add($script:WikiBaseRefs[$i]); $trees.Add($script:WikiBaseTrees[$i]) }
    }
    $k = 0
    foreach ($l in (Get-WikiTextLines $r.Out)) {
        $f = $l.Split([char]9)
        if (($f.Length -lt 4) -or ($f[0].Length -eq 0) -or ($f[2].Length -ne 0) -or $seen.Contains($f[0])) { continue }
        $t = 0L
        if (-not [long]::TryParse($f[1], [Globalization.NumberStyles]::Integer, [Globalization.CultureInfo]::InvariantCulture, [ref]$t)) { $t = 0L }
        if ((-not $All) -and ($t -lt $cut)) { break }
        [void]$seen.Add($f[0]); $out.Add($f[0]); $trees.Add($f[3]); $k++
        if ((-not $All) -and ($k -eq 40)) { break }
    }
    if ($All) {
        $script:WikiCandidatesAll = $out.ToArray(); $script:WikiCandidateTreesAll = $trees.ToArray(); $script:WikiCandidatesAllDone = $true
        return ,$script:WikiCandidatesAll
    }
    $script:WikiCandidates = $out.ToArray()
    $script:WikiCandidateTrees = $trees.ToArray()
    $script:WikiCandidatesDone = $true
    return ,$script:WikiCandidates
}

function Test-WikiCopyPath([string]$Path) {
    # _wiki_copy_path_ok
    $w = '/' + $Path + '/'
    if (($Path.Length -eq 0) -or ($w.IndexOf('//', $script:WikiOrd) -ge 0) -or ($w.IndexOf('/./', $script:WikiOrd) -ge 0) -or
        ($w.IndexOf('/../', $script:WikiOrd) -ge 0) -or ($Path -cmatch '[\x00-\x1F\x7F"\\]') -or ($Path -cmatch '\A[A-Za-z]:')) {
        Write-WikiErr ('''' + (ConvertTo-WikiSafe $Path) + ''' is not a path relative to the wiki directory')
        return $false
    }
    return $true
}

function Test-WikiIsLink([string]$Path) {
    try { $a = [int]([IO.FileInfo]::new($Path)).Attributes } catch { return $false }
    return (($a -ne -1) -and (($a -band [int][IO.FileAttributes]::ReparsePoint) -ne 0))
}

function Test-WikiCopyFile([string]$Root, [string]$Rel) {
    # _wiki_copy_file_ok: <root>/<rel> is a regular file and no part of <rel> is a symbolic link
    $p = $Root
    foreach ($c in $Rel.Split([char]'/')) {
        $p = $p + '/' + $c
        if (Test-WikiIsLink $p) { return $false }
    }
    return (Test-WikiRegularFile $p)
}

function Get-WikiWorktreeCopies([string]$Rel) {
    $r = Invoke-WikiBasesGit @('worktree', 'list', '--porcelain')
    if ($r.ExitCode -ne 0) { Write-WikiErr 'git worktree list failed'; return $null }
    $out = [System.Collections.Generic.List[string]]::new()
    foreach ($l in (Get-WikiTextLines $r.Out)) {
        if (-not $l.StartsWith('worktree ', $script:WikiOrd) -or $l.Length -le 9) { continue }
        $wt = $l.Substring(9)
        if (Test-WikiCopyFile $wt ($script:WikiTopRel + '/' + $Rel)) { $out.Add($wt + '/' + $script:WikiTopRel + '/' + $Rel) }
    }
    return ,($out.ToArray())
}

function Get-WikiRefCopies([string]$Rel, [switch]$All) {
    # _wiki_ref_copies: @(ref, blob) pairs for the candidate refs whose tree holds <rel> as a
    # regular file, from one diff-tree --stdin against the empty tree. [R1-17 review 2] git echoes
    # "<empty> <tree>" for every pair it could read and none for a tree it cannot read (exit 0
    # still): a tree without its echo is an error ($null), never "no copy".
    $pairs = [System.Collections.Generic.List[object]]::new()
    if ($All) { $cands = $script:WikiCandidatesAll; $trees = $script:WikiCandidateTreesAll }
    else { $cands = $script:WikiCandidates; $trees = $script:WikiCandidateTrees }
    if ($cands.Length -eq 0) { return ,($pairs.ToArray()) }
    $want = $script:WikiTopRel + '/' + $Rel
    $e = '4b825dc642cb6eb9a060e54bf8d69288fbee4904'
    if ($trees[0].Length -eq 64) { $e = '6ef19b41225c5369f1c104d45d8d85efa9b057b53b14b4b9b939dd74decc5321' }
    $sb = [System.Text.StringBuilder]::new()
    $seen = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    foreach ($t in $trees) { if ($t -and $seen.Add($t)) { [void]$sb.Append($e).Append(' ').Append($t).Append([char]10) } }
    $r = Invoke-WikiGitRaw @('diff-tree', '--stdin', '-r', '--raw', '--no-relative', '--', $want) $sb.ToString()
    if (@($r.Err).Count -gt 0) { Write-WikiGitErr $r }
    if ($r.ExitCode -ne 0) { Write-WikiErr ('git diff-tree failed (reading the candidate refs'' trees for ' + (ConvertTo-WikiSafe $Rel) + ')'); return $null }
    $blob = [System.Collections.Generic.Dictionary[string,string]]::new([StringComparer]::Ordinal)
    $hdr = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    $cur = ''
    foreach ($l in $script:WikiUtf8.GetString($r.Out).Split([char]10)) {
        if ($l -cmatch '\A[0-9a-f]+ ([0-9a-f]+)\z') { $cur = $Matches[1]; [void]$hdr.Add($cur); continue }
        if (-not $l.StartsWith(':', $script:WikiOrd)) { continue }
        $tab = $l.IndexOf([char]9)
        if (($tab -lt 0) -or -not [string]::Equals($l.Substring($tab + 1), $want, $script:WikiOrd)) { continue }
        $m = $l.Substring(0, $tab).Split([char]32)
        if (($m.Length -ge 4) -and ([string]::Equals($m[1], '100644', $script:WikiOrd) -or [string]::Equals($m[1], '100755', $script:WikiOrd))) { $blob[$cur] = $m[3] }
    }
    $bad = [System.Collections.Generic.List[string]]::new()
    for ($i = 0; $i -lt $cands.Length; $i++) { if ($trees[$i] -and -not $hdr.Contains($trees[$i])) { $bad.Add($cands[$i]) } }
    if ($bad.Count -gt 0) {
        $names = [string]::Join(' ', $bad.ToArray())
        if ($script:WikiPartial) {
            Write-WikiNotice 'partial-clone' ('this clone is partial (git clone --filter): the tree of ' + $names + ' was never fetched, and the tool never fetches; git fetch brings it')
            Write-WikiErr 'cannot read every copy: a tree was never fetched into this partial clone'
        } else {
            Write-WikiErr ('cannot read the tree of ' + (ConvertTo-WikiSafe $names) + ' (git''s message is above): a missing or damaged object (git fsck names it)')
        }
        return $null
    }
    for ($i = 0; $i -lt $cands.Length; $i++) {
        if ($blob.ContainsKey($trees[$i])) { $pairs.Add([string[]]@($cands[$i], $blob[$trees[$i]])) }
    }
    return ,($pairs.ToArray())
}

function Get-WikiCopySources([string]$Path, [switch]$All) {
    if (-not (Test-WikiCopyPath $Path)) { return $null }
    $cands = Get-WikiCandidateRefs -All:$All
    if ($null -eq $cands) { return $null }
    $out = [System.Collections.Generic.List[string]]::new()
    if (-not $script:WikiTopRel) {
        if (Test-WikiCopyFile $script:WikiDir $Path) { $out.Add('worktree' + $script:WikiTab + $script:WikiDir + '/' + $Path) }
        return ,($out.ToArray())
    }
    $wts = Get-WikiWorktreeCopies $Path
    if ($null -eq $wts) { return $null }
    $refs = Get-WikiRefCopies $Path -All:$All
    if ($null -eq $refs) { return $null }
    foreach ($f in $wts) { $out.Add('worktree' + $script:WikiTab + $f) }
    foreach ($p in $refs) { $out.Add('ref' + $script:WikiTab + $p[0]) }
    return ,($out.ToArray())
}

function Get-WikiCopyLines([byte[]]$Data, [int]$Start, [int]$Count) {
    # One copy's lines, as bash frames them: split at LF, a trailing CR dropped, a leading UTF-8
    # BOM dropped (and a first line that holds only it, a CR aside), a last line without LF kept;
    # NUL read as U+0001 (bash maps it before awk counts the bytes).
    $into = [System.Collections.Generic.List[string]]::new()
    $end = $Start + $Count
    $s = $Start
    $first = $true
    while ($s -lt $end) {
        $k = [Array]::IndexOf($Data, [byte]10, $s, $end - $s)
        if ($k -lt 0) { $e = $end; $next = $end } else { $e = $k; $next = $k + 1 }
        $a = $s; $len = $e - $s
        $skip = $false
        if ($first) {
            $first = $false
            if (($len -ge 3) -and ($Data[$a] -eq 0xEF) -and ($Data[$a + 1] -eq 0xBB) -and ($Data[$a + 2] -eq 0xBF)) {
                $a += 3; $len -= 3
                if (($len -eq 0) -or (($len -eq 1) -and ($Data[$a] -eq 13))) { $skip = $true }
            }
        }
        if (-not $skip) {
            if (($len -gt 0) -and ($Data[$a + $len - 1] -eq 13)) { $len-- }
            $buf = [byte[]]::new($len)
            [Array]::Copy($Data, $a, $buf, 0, $len)
            for ($j = 0; $j -lt $len; $j++) { if ($buf[$j] -eq 0) { $buf[$j] = 1 } }
            $into.Add($script:WikiUtf8.GetString($buf))
        }
        $s = $next
    }
    return ,($into.ToArray())
}

function Get-WikiCopies([string]$Path, [switch]$All) {
    # wiki_copies_framed: one object per copy (Kind, Where, Lines); $null on failure. The array is
    # passed on whole (an empty one stays an empty array, never $null).
    $c = Get-WikiCopiesCore $Path ([bool]$All) $false
    if ($null -eq $c) { return $null }
    return ,$c
}

function Get-WikiCopiesCore([string]$Path, [bool]$All, [bool]$Distinct) {
    # Get-WikiCopies; with $Distinct, a ref whose blob was returned already is left out
    if (-not (Test-WikiCopyPath $Path)) { return $null }
    $cands = Get-WikiCandidateRefs -All:$All
    if ($null -eq $cands) { return $null }
    $out = [System.Collections.Generic.List[object]]::new()
    $files = @()
    $refs = @()
    if (-not $script:WikiTopRel) {
        if (Test-WikiCopyFile $script:WikiDir $Path) { $files = @($script:WikiDir + '/' + $Path) }
    } else {
        $files = Get-WikiWorktreeCopies $Path
        if ($null -eq $files) { return $null }
        $refs = Get-WikiRefCopies $Path -All:$All
        if ($null -eq $refs) { return $null }
    }
    foreach ($f in @($files)) {
        try { $d = [IO.File]::ReadAllBytes($f) }
        catch {
            # the reader's own message first (bash: wc's or cat's), then the tool's line, as in bash
            Write-WikiErrRaw ([string]$_.Exception.Message)
            Write-WikiErr 'cannot read a worktree copy (the message above names it)'; return $null
        }
        $out.Add([pscustomobject]@{ Kind = 'worktree'; Where = $f; Lines = (Get-WikiCopyLines $d 0 $d.Length) })
    }
    if (@($refs).Count -gt 0) {
        $blobs = [System.Collections.Generic.List[string]]::new()
        $seen = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
        foreach ($p in $refs) { if ($seen.Add($p[1])) { $blobs.Add($p[1]) } }
        $sb = [System.Text.StringBuilder]::new()
        foreach ($b in $blobs) { [void]$sb.Append($b).Append([char]10) }
        $r = Invoke-WikiGitRaw @('cat-file', '--batch=%(objecttype) %(objectsize)') $sb.ToString()
        if (@($r.Err).Count -gt 0) { Write-WikiGitErr $r }
        if ($r.ExitCode -ne 0) { Write-WikiErr 'git cat-file --batch failed (reading the refs'' copies)'; return $null }
        $text = [System.Collections.Generic.Dictionary[string,string[]]]::new([StringComparer]::Ordinal)
        $miss = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
        $data = $r.Out
        $pos = 0
        foreach ($b in $blobs) {
            if ($pos -ge $data.Length) { [void]$miss.Add($b); continue }
            $k = [Array]::IndexOf($data, [byte]10, $pos)
            if ($k -lt 0) { [void]$miss.Add($b); $pos = $data.Length; continue }
            $head = $script:WikiUtf8.GetString($data, $pos, $k - $pos)
            $pos = $k + 1
            $m = [regex]::Match($head, '\A([a-z]+) ([0-9]+)\z')
            if (-not $m.Success) { [void]$miss.Add($b); continue }      # "<blob> missing": no content follows
            $size = [int]$m.Groups[2].Value
            if ($pos + $size -gt $data.Length) { Write-WikiErr 'git cat-file --batch failed (reading the refs'' copies)'; return $null }
            $text[$b] = Get-WikiCopyLines $data $pos $size
            $pos += $size + 1
        }
        $missed = [System.Collections.Generic.List[string]]::new()
        foreach ($p in $refs) { if ($miss.Contains($p[1])) { $missed.Add($p[0]) } }
        if ($missed.Count -gt 0) {
            $names = [string]::Join(' ', $missed.ToArray())
            if ($script:WikiPartial) {
                Write-WikiNotice 'partial-clone' ('this clone is partial (git clone --filter): the copy on ' + $names + ' was never fetched, and the tool never fetches; git fetch, or reading the file once (git show <ref>:<path>), brings it')
                Write-WikiErr 'cannot read every copy: a blob was never fetched into this partial clone'
            } else {
                Write-WikiErr ('cannot read the copy on ' + (ConvertTo-WikiSafe $names) + ': its blob is missing or damaged (git fsck names it)')
            }
            return $null
        }
        $shown = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
        foreach ($p in $refs) {
            if ((-not $shown.Add($p[1])) -and $Distinct) { continue }
            $out.Add([pscustomobject]@{ Kind = 'ref'; Where = $p[0]; Lines = $text[$p[1]] })
        }
    }
    return ,($out.ToArray())
}

function Get-WikiAllCopies([string]$Path, [switch]$All, [switch]$Distinct) {
    # wiki_all_copies: every line of every copy, in order; -Distinct: each ref blob once
    $copies = Get-WikiCopiesCore $Path ([bool]$All) ([bool]$Distinct)
    if ($null -eq $copies) { return $null }
    $lines = [System.Collections.Generic.List[string]]::new()
    foreach ($c in $copies) { foreach ($l in $c.Lines) { $lines.Add($l) } }
    return ,($lines.ToArray())
}

# --- The subcommand -----------------------------------------------------------------------------

$script:WikiBasesUsage = 'bases takes --show, --detect or --write "<ref> <ref>..."'

function Assert-WikiBasesGit {
    if (-not (Initialize-WikiWorkTree)) {
        $r = Invoke-WikiGit $script:WikiRoot @('rev-parse', '--show-toplevel')
        Write-WikiGitErr $r
        Exit-WikiRefuse ('bases: ' + (ConvertTo-WikiSafe $script:WikiRoot) + ' is not in a git work tree')
    }
}

function Write-WikiBasesShallowNote {
    $r = Invoke-WikiBasesGit @('rev-parse', '--is-shallow-repository')
    if (($r.ExitCode -eq 0) -and [string]::Equals([string]$r.Out, 'true', $script:WikiOrd)) {
        Write-WikiNotice 'bases-shallow' 'this clone is shallow: its history stops at the shallow boundary, so the commits counted for HEAD''s base and the merges bases --detect counts may be incomplete (git fetch --unshallow fetches the rest)'
    }
}

function Show-WikiBases {
    Write-WikiBasesShallowNote
    if (-not (Import-WikiBases)) { Exit-WikiInternal 'cannot read the bases (git''s message is above)' }
    if (-not (Find-WikiHeadBase)) { Exit-WikiInternal 'cannot choose the base for HEAD (git''s message is above)' }
    $lf = $script:WikiLf
    if (-not $script:WikiBasesHaveConfig) { $o = 'configured: none (sumela.baseRefs is not set; bases --detect proposes a list)' + $lf }
    elseif ($script:WikiBasesConfigured -cmatch '\A[\s]*\z') { $o = 'configured: none (sumela.baseRefs is empty)' + $lf }
    else { $o = 'configured: ' + (ConvertTo-WikiSafe $script:WikiBasesConfigured) + $lf }
    $o += 'fallback: ' + (ConvertTo-WikiSafe $script:WikiBasesFallback) + $lf
    if ([string]::Equals($script:WikiBaseSource, 'none', $script:WikiOrd)) {
        $why = ''
        if ($script:WikiBasesSkipped) { $why = '; skipped: ' + (ConvertTo-WikiSafe $script:WikiBasesSkipped) }
        $o += 'bases: none (no configured base and no fallback ref' + $why + ')' + $lf
    } else {
        if ([string]::Equals($script:WikiBaseSource, 'configured', $script:WikiOrd)) { $why = 'sumela.baseRefs' } else { $why = 'the fallback chain' }
        if ($script:WikiBasesSkipped) { $why += '; skipped: ' + $script:WikiBasesSkipped }
        $o += 'bases: ' + (ConvertTo-WikiSafe ([string]::Join(' ', $script:WikiBaseNames))) + ' (' + (ConvertTo-WikiSafe $why) + ')' + $lf
    }
    if ($script:WikiHeadRef) { $br = $script:WikiHeadRef.Substring(11) } else { $br = 'detached' }
    switch -CaseSensitive ($script:WikiHeadBaseHow) {
        'none' { $why = 'no base' }
        'detached' { $why = 'a detached HEAD: the first base' }
        'base-checkout' {
            $sn = Get-WikiBaseNameOf $script:WikiHeadSelfBase
            if ($sn.EndsWith('/HEAD', $script:WikiOrd)) { $sn += ' (= ' + (Get-WikiShortRef $script:WikiHeadSelfBase) + ')' }     # origin/HEAD (= origin/main)
            $why = 'a base checkout of ' + $sn + ': the first base'
        }
        'only' { $why = 'the only base' }
        'unborn' { $why = 'HEAD has no commit yet: the first base' }
        'nearest' { $why = 'the nearest base; <base>..HEAD/HEAD..<base>: ' + $script:WikiHeadBaseCounts }
        'uncounted' { $why = 'the first base: commits in <base>..HEAD could not be counted (' + $script:WikiHeadBaseCounts + ')' }
    }
    $name = $script:WikiHeadBaseName
    if (-not $name) { $name = 'none' }
    $o += 'HEAD: ' + (ConvertTo-WikiSafe $br) + ' -> ' + (ConvertTo-WikiSafe $name) + ' (' + (ConvertTo-WikiSafe $why) + ')' + $lf
    Write-WikiOut $o
}

function Get-WikiDetectLine {
    # _wiki_bases_detect's computation; returns the line ('' when none qualifies)
    $cut = (Get-WikiUnixNow) - 90 * 86400
    $r = Invoke-WikiBasesGit @('for-each-ref', '--sort=-committerdate', '--format=%(refname)%09%(objectname)%09%(committerdate:unix)%09%(symref)', 'refs/heads', 'refs/remotes')
    if ($r.ExitCode -ne 0) { Exit-WikiInternal 'git for-each-ref failed (listing the remote refs)' }
    $heads = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    $headt = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    $cref = [System.Collections.Generic.List[string]]::new()
    $ctip = [System.Collections.Generic.List[string]]::new()
    $csl = [System.Collections.Generic.List[int]]::new()
    $tips = [System.Collections.Generic.SortedSet[string]]::new([StringComparer]::Ordinal)
    foreach ($l in (Get-WikiTextLines $r.Out)) {
        $f = $l.Split([char]9)
        if ($f.Length -lt 4) { continue }
        if ($f[0].StartsWith('refs/heads/', $script:WikiOrd)) { [void]$heads.Add($f[0].Substring(11)); continue }
        if (-not $f[0].StartsWith('refs/remotes/', $script:WikiOrd)) { continue }
        if ($f[3].Length -ne 0) { if ($f[0].EndsWith('/HEAD', $script:WikiOrd)) { [void]$headt.Add($f[3]) }; continue }
        $t = 0L
        if (-not [long]::TryParse($f[2], [Globalization.NumberStyles]::Integer, [Globalization.CultureInfo]::InvariantCulture, [ref]$t)) { $t = 0L }
        if ($t -lt $cut) { continue }
        $cref.Add($f[0]); $ctip.Add($f[1]); $csl.Add($f[0].Split([char]'/').Length - 1); [void]$tips.Add($f[1])
    }
    $inw = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    $fp = [System.Collections.Generic.Dictionary[string,string]]::new([StringComparer]::Ordinal)
    $par = [System.Collections.Generic.Dictionary[string,string[]]]::new([StringComparer]::Ordinal)
    if ($tips.Count -gt 0) {
        $sb = [System.Text.StringBuilder]::new()
        foreach ($t in $tips) { [void]$sb.Append($t).Append([char]10) }
        $g = Invoke-WikiGitRaw @('rev-list', '--parents', '--timestamp', ('--max-age=' + $cut), '--stdin') $sb.ToString()
        if (@($g.Err).Count -gt 0) { Write-WikiGitErr $g }
        if ($g.ExitCode -ne 0) { Exit-WikiInternal 'git rev-list failed (walking the last 90 days)' }
        foreach ($l in $script:WikiUtf8.GetString($g.Out).Split([char]10)) {
            $f = $l.Split([char]32)
            if ($f.Length -lt 2 -or $f[1].Length -eq 0) { continue }
            $c = $f[1]
            [void]$inw.Add($c)
            $ps = [string[]]::new($f.Length - 2)
            for ($i = 2; $i -lt $f.Length; $i++) { $ps[$i - 2] = $f[$i] }
            $par[$c] = $ps
            if ($ps.Length -ge 1) { $fp[$c] = $ps[0] }
        }
    }
    $nc = $cref.Count
    # Passes [R1-17 review 2]: as wiki-bases.sh. Each pass after the first also leaves out the
    # merges that bring in any line an earlier pass chose ($ex, which only grows); they stop when a
    # pass chooses what the one before chose, at five at most.
    $ex = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    $prev = $null
    $bo = 0; $ba = 0
    for ($pass = 1; $pass -le 5; $pass++) {
        $taken = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
        $picked = [System.Collections.Generic.HashSet[int]]::new()
        $order = [System.Collections.Generic.List[int]]::new()
        while ($order.Count -lt 10) {
            # seg: the untaken first-parent line from each tip, memoized for this round: all merges,
            # own merges (that bring in no chosen line), commits that are no merge, commits above the
            # first merge
            $mAll = [System.Collections.Generic.Dictionary[string,int]]::new([StringComparer]::Ordinal)
            $mOwn = [System.Collections.Generic.Dictionary[string,int]]::new([StringComparer]::Ordinal)
            $mNm = [System.Collections.Generic.Dictionary[string,int]]::new([StringComparer]::Ordinal)
            $mAb = [System.Collections.Generic.Dictionary[string,int]]::new([StringComparer]::Ordinal)
            $best = -1
            for ($k = 0; $k -lt $nc; $k++) {
                if ($picked.Contains($k)) { continue }
                $t = $ctip[$k]
                if ((-not $inw.Contains($t)) -or $taken.Contains($t)) { continue }
                $stk = [System.Collections.Generic.List[string]]::new()
                $c = $t
                while (($null -ne $c) -and $inw.Contains($c) -and (-not $taken.Contains($c)) -and (-not $mAll.ContainsKey($c))) {
                    $stk.Add($c)
                    if ($fp.ContainsKey($c)) { $c = $fp[$c] } else { $c = $null }
                }
                if (($null -ne $c) -and $mAll.ContainsKey($c)) { $o1 = $mAll[$c]; $o2 = $mOwn[$c]; $m1 = $mNm[$c]; $a1 = $mAb[$c] } else { $o1 = 0; $o2 = 0; $m1 = 0; $a1 = 0 }
                for ($j = $stk.Count - 1; $j -ge 0; $j--) {
                    $x = $stk[$j]
                    $px = $par[$x]
                    if ($px.Length -gt 1) {
                        $sy = $false
                        for ($q = 1; $q -lt $px.Length; $q++) { if ($taken.Contains($px[$q]) -or $ex.Contains($px[$q])) { $sy = $true } }
                        $o1++; if (-not $sy) { $o2++ }; $a1 = 0
                    } else { $m1++; $a1++ }
                    $mAll[$x] = $o1; $mOwn[$x] = $o2; $mNm[$x] = $m1; $mAb[$x] = $a1
                }
                if ($mNm[$t] -gt 0) { $o = $mOwn[$t] } else { $o = $mAll[$t] }
                $a = $mAb[$t]
                $win = $false
                if (($best -lt 0) -or ($o -gt $bo)) { $win = $true }
                elseif (($o -eq $bo) -and ($a -lt $ba)) { $win = $true }
                elseif (($o -eq $bo) -and ($a -eq $ba)) {
                    # a tie: the ref a remote HEAD names, then fewer "/", then the name
                    $hk = $headt.Contains($cref[$k]); $hb = $headt.Contains($cref[$best])
                    if ($hk -ne $hb) { $win = $hk }
                    elseif ($csl[$k] -ne $csl[$best]) { $win = ($csl[$k] -lt $csl[$best]) }
                    else { $win = ([string]::CompareOrdinal($cref[$k], $cref[$best]) -lt 0) }
                }
                if ($win) { $best = $k; $bo = $o; $ba = $a }
            }
            if (($best -lt 0) -or ($bo -lt 10)) { break }
            [void]$picked.Add($best); $order.Add($best)
            $c = $ctip[$best]
            while (($null -ne $c) -and $inw.Contains($c) -and (-not $taken.Contains($c))) {
                [void]$taken.Add($c)
                if ($fp.ContainsKey($c)) { $c = $fp[$c] } else { $c = $null }
            }
        }
        $sig = [string]::Join(' ', @($order | ForEach-Object { [string]$_ }))
        if (($null -ne $prev) -and [string]::Equals($sig, $prev, $script:WikiOrd)) { break }
        $prev = $sig
        foreach ($c in $taken) { [void]$ex.Add($c) }
    }
    $chosen = $order.Count
    if ($chosen -eq 0) { return '' }
    # Containment: one walk over the window (every parent) from each chosen tip.
    $key1 = [int[]]::new($chosen)
    $key2 = [int[]]::new($chosen)
    for ($i = 0; $i -lt $chosen; $i++) {
        $a = $order[$i]
        $seen = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
        $q = [System.Collections.Generic.Queue[string]]::new()
        [void]$seen.Add($ctip[$a]); $q.Enqueue($ctip[$a])
        while ($q.Count -gt 0) {
            $c = $q.Dequeue()
            if (-not $par.ContainsKey($c)) { continue }
            foreach ($p in $par[$c]) { if ($inw.Contains($p) -and $seen.Add($p)) { $q.Enqueue($p) } }
        }
        $k1 = 0
        for ($j = 0; $j -lt $chosen; $j++) { if (($j -ne $i) -and $seen.Contains($ctip[$order[$j]])) { $k1++ } }
        $key1[$i] = $k1
        if ($headt.Contains($cref[$a])) { $key2[$i] = 1 } else { $key2[$i] = 0 }
    }
    $pos = [System.Collections.Generic.List[int]]::new()
    for ($i = 0; $i -lt $chosen; $i++) { $pos.Add($i) }
    for ($i = 1; $i -lt $chosen; $i++) {          # insertion sort: key1, then a remote HEAD, descending; stable
        $x = $pos[$i]; $j = $i - 1
        while (($j -ge 0) -and (($key1[$x] -gt $key1[$pos[$j]]) -or (($key1[$x] -eq $key1[$pos[$j]]) -and ($key2[$x] -gt $key2[$pos[$j]])))) {
            $pos[$j + 1] = $pos[$j]; $j--
        }
        $pos[$j + 1] = $x
    }
    $names = [System.Collections.Generic.List[string]]::new()
    foreach ($i in $pos) {
        $rf = $cref[$order[$i]]
        $s = $rf.Substring(13)
        if ($heads.Contains($s)) { $names.Add($rf) } else { $names.Add($s) }
    }
    return [string]::Join(' ', $names.ToArray())
}

function Invoke-WikiBases([string[]]$Arguments) {
    $a = @($Arguments)
    if ($a.Count -lt 1) { Exit-WikiUsage $script:WikiBasesUsage }
    $mode = [string]$a[0]
    if ([string]::Equals($mode, '--write', $script:WikiOrd)) {
        return (Invoke-WikiBash (@('bases') + [string[]]$a))
    }
    if ([string]::Equals($mode, '--show', $script:WikiOrd)) {
        if ($a.Count -ne 1) { Exit-WikiUsage 'bases --show takes no argument' }
        Assert-WikiBasesGit
        Show-WikiBases
        return 0
    }
    if ([string]::Equals($mode, '--detect', $script:WikiOrd)) {
        if ($a.Count -ne 1) { Exit-WikiUsage 'bases --detect takes no argument' }
        Assert-WikiBasesGit
        Write-WikiBasesShallowNote
        $line = Get-WikiDetectLine
        if ($line) { Write-WikiOut ((ConvertTo-WikiSafe $line) + $script:WikiLf) }
        else { Write-WikiErr 'bases --detect: no remote-tracking ref was the first-parent target of 10 or more merges in the last 90 days, so none is proposed; the bases in use stay as bases --show prints them. bases --write "<ref>" records one by hand.' }
        return 0
    }
    Exit-WikiUsage ('bases: unknown argument ''' + (ConvertTo-WikiSafe $mode) + ''' (' + $script:WikiBasesUsage + ')')
}
