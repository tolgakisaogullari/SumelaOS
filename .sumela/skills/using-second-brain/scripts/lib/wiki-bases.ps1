# lib/wiki-bases.ps1 - sumela-wiki.ps1 bases (R1-17), twin of lib/wiki-bases.sh, which documents
# the subcommand and the helpers in full. Dot-sourced by the dispatcher for `bases`; --show and
# --detect are full twins (the same lines, byte for byte, the same notices and exit codes);
# --write changes the repository's config, so it runs sumela-wiki.sh through Git Bash
# (Get-GitBash; never bash from PATH on Windows) [RU-I9], as every subcommand that changes
# something does. Keep this file ASCII-only.
#
# Shared ref helpers, the twins of wiki-bases.sh's (R1-18 and R1-19 call these):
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
#   Find-WikiHeadBase         (wiki_head_base_find) -> $true or $false. Sets $script:WikiHeadRef,
#                             WikiHeadOnBase, WikiHeadBase, WikiHeadBaseName, WikiHeadBaseHow and
#                             WikiHeadBaseCounts (HEAD_REF ... HEAD_BASE_COUNTS)
#   Get-WikiHeadBase          (wiki_head_base) -> the full refname, or $null when there is no base
#   Get-WikiCandidateRefs     (wiki_candidate_refs) -> [string[]] full refnames (cached in
#                             $script:WikiCandidates), or $null when git fails
#   Get-WikiCopySources <wiki-relative path>
#                             (wiki_copy_sources) -> [string[]] "worktree<TAB><path>" and
#                             "ref<TAB><refname>" lines, exactly as bash prints them; $null on failure
#   Get-WikiAllCopies <wiki-relative path>
#                             (wiki_all_copies) -> [string[]] every line of every copy, in the same
#                             order (CRs and a leading BOM per copy dropped; NUL read as U+0001);
#                             $null on failure
#   Invoke-WikiGitRaw <args> [<stdin text>]
#                             git at $WikiTop as Invoke-WikiTopGit runs it, with <stdin text> (UTF-8)
#                             on stdin; returns ExitCode, Out (stdout, [byte[]]) and Err (stderr lines)

if (-not (Get-Variable -Name WikiBasesLib -Scope Script -ErrorAction SilentlyContinue)) {
    $script:WikiBasesLib = $true
    $script:WikiBasesLoaded = $false
    $script:WikiBaseRefs = [string[]]@()
    $script:WikiBaseNames = [string[]]@()
    $script:WikiFirstBase = ''
    $script:WikiBaseSource = ''
    $script:WikiBasesConfigured = ''
    $script:WikiBasesHaveConfig = $false
    $script:WikiBasesFallback = ''
    $script:WikiBasesSkipped = ''
    $script:WikiHeadDone = $false
    $script:WikiHeadRef = ''
    $script:WikiHeadOnBase = $false
    $script:WikiHeadBase = ''
    $script:WikiHeadBaseName = ''
    $script:WikiHeadBaseHow = ''
    $script:WikiHeadBaseCounts = ''
    $script:WikiCandidatesDone = $false
    $script:WikiCandidates = [string[]]@()
    $script:WikiAB = ''
    $script:WikiBasesRefMap = $null
    $script:WikiBasesDef = ''
    $script:WikiGitExe = $null
}

# --- git with stdin and raw output -------------------------------------------------------------

function ConvertTo-WikiArgText([string]$Value) {
    # One argument, quoted by the rule Windows programs use to split a command line (only where
    # ProcessStartInfo.ArgumentList is missing: Windows PowerShell 5.1).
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

function Invoke-WikiGitRaw([string[]]$GitArgs, [string]$InputText) {
    # git -C $WikiTop with Invoke-WikiTopGit's settings (a hook's GIT_* cleared, literal
    # pathspecs, hooks and the fsmonitor off, core.quotepath=off); $InputText as UTF-8 on stdin;
    # stdout kept as bytes, so a blob's size counts what git sent.
    if (-not (Initialize-WikiWorkTree)) { Exit-WikiInternal ('wiki_git: ' + (ConvertTo-WikiSafe $script:WikiRoot) + ' is not in a git work tree') }
    if ($null -eq $script:WikiGitExe) {
        $g = @(Get-Command git -CommandType Application -ErrorAction SilentlyContinue)
        if ($g.Count -eq 0) { return [pscustomobject]@{ ExitCode = 127; Out = [byte[]]@(); Err = [string[]]@('git is not on PATH') } }
        $script:WikiGitExe = $g[0].Path
    }
    $all = @('-C', $script:WikiTop, '-c', 'core.quotepath=off', '-c', 'core.hooksPath=/dev/null/sumela-wiki-no-hooks', '-c', 'core.fsmonitor=false') + @($GitArgs)
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $script:WikiGitExe
    if ($null -ne $psi.PSObject.Properties['ArgumentList']) { foreach ($x in $all) { $psi.ArgumentList.Add([string]$x) } }
    else { $psi.Arguments = [string]::Join(' ', @($all | ForEach-Object { ConvertTo-WikiArgText ([string]$_) })) }
    $psi.UseShellExecute = $false
    $psi.RedirectStandardInput = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.StandardErrorEncoding = $script:WikiUtf8
    $psi.WorkingDirectory = (Get-Location -PSProvider FileSystem).ProviderPath
    foreach ($n in @('GIT_DIR', 'GIT_WORK_TREE', 'GIT_COMMON_DIR', 'GIT_INDEX_FILE', 'GIT_PREFIX')) {
        if ($psi.EnvironmentVariables.ContainsKey($n)) { $psi.EnvironmentVariables.Remove($n) }
    }
    $psi.EnvironmentVariables['GIT_LITERAL_PATHSPECS'] = '1'
    try { $p = [Diagnostics.Process]::Start($psi) }
    catch { return [pscustomobject]@{ ExitCode = 127; Out = [byte[]]@(); Err = [string[]]@([string]$_.Exception.Message) } }
    try {
        $ms = New-Object IO.MemoryStream
        $copy = $p.StandardOutput.BaseStream.CopyToAsync($ms)
        $errTask = $p.StandardError.ReadToEndAsync()
        try {
            if ($InputText) {
                $b = $script:WikiUtf8.GetBytes($InputText)
                $p.StandardInput.BaseStream.Write($b, 0, $b.Length)
                $p.StandardInput.BaseStream.Flush()
            }
        } catch [IO.IOException] { }          # git stopped reading: its exit code and stderr say why
        try { $p.StandardInput.Close() } catch { }
        $p.WaitForExit()
        $copy.Wait()
        $errText = [string]$errTask.Result
        $errLines = New-Object System.Collections.Generic.List[string]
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

# --- Names and refs --------------------------------------------------------------------------------

function Test-WikiBaseName([string]$Name) {
    # _wiki_bases_name_ok
    if ($Name -cmatch '[\x00-\x1F\x7F ~^:?*\[\\]') { return $false }
    if ($Name -cmatch '\A(-.*|/.*|.*/|.*\.|.*\.lock|.*\.\..*|.*@\{.*|.*//.*|@)?\z') { return $false }
    return $true
}

function Read-WikiBasesRefs([string[]]$Names) {
    # _wiki_bases_refs: one for-each-ref; $script:WikiBasesRefMap: refname -> symbolic ref target
    $pats = New-Object System.Collections.Generic.List[string]
    foreach ($n in @($Names)) {
        if ($n.StartsWith('refs/heads/', $script:WikiOrd) -or $n.StartsWith('refs/remotes/', $script:WikiOrd)) { $pats.Add($n) }
        elseif ($n.StartsWith('refs/', $script:WikiOrd)) { }
        elseif ($n.StartsWith('heads/', $script:WikiOrd) -or $n.StartsWith('remotes/', $script:WikiOrd)) {
            $pats.Add('refs/' + $n); $pats.Add('refs/heads/' + $n); $pats.Add('refs/remotes/' + $n); $pats.Add('refs/remotes/' + $n + '/HEAD')
        } else { $pats.Add('refs/heads/' + $n); $pats.Add('refs/remotes/' + $n); $pats.Add('refs/remotes/' + $n + '/HEAD') }
    }
    if ($script:WikiBasesDef) { $pats.Add('refs/heads/' + $script:WikiBasesDef) }
    foreach ($x in @('refs/remotes/origin/HEAD', 'refs/remotes/origin/main', 'refs/remotes/origin/master', 'refs/heads/main', 'refs/heads/master')) { $pats.Add($x) }
    $r = Invoke-WikiBasesGit (@('for-each-ref', '--format=%(refname)%09%(symref)') + $pats.ToArray())
    if ($r.ExitCode -ne 0) { Write-WikiErr 'git for-each-ref failed (listing the bases)'; return $false }
    $map = New-Object 'System.Collections.Generic.Dictionary[string,string]' ([StringComparer]::Ordinal)
    foreach ($l in (Get-WikiTextLines $r.Out)) {
        $i = $l.IndexOf([char]9)
        if ($i -lt 0) { continue }
        $map[$l.Substring(0, $i)] = $l.Substring($i + 1)
    }
    $script:WikiBasesRefMap = $map
    return $true
}

function Find-WikiBaseRef([string]$Name) {
    # _wiki_bases_lookup: the full refname <name> names (a symbolic ref resolved), or $null
    if ($Name.StartsWith('refs/heads/', $script:WikiOrd) -or $Name.StartsWith('refs/remotes/', $script:WikiOrd)) { $c = @($Name) }
    elseif ($Name.StartsWith('refs/', $script:WikiOrd)) { return $null }
    elseif ($Name.StartsWith('heads/', $script:WikiOrd) -or $Name.StartsWith('remotes/', $script:WikiOrd)) { $c = @(('refs/' + $Name), ('refs/heads/' + $Name), ('refs/remotes/' + $Name), ('refs/remotes/' + $Name + '/HEAD')) }
    else { $c = @(('refs/heads/' + $Name), ('refs/remotes/' + $Name), ('refs/remotes/' + $Name + '/HEAD')) }
    foreach ($x in $c) {
        if ($script:WikiBasesRefMap.ContainsKey($x)) {
            $s = $script:WikiBasesRefMap[$x]
            if ($s) { return $s }
            return $x
        }
    }
    return $null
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
    $r = Invoke-WikiBasesGit @('config', '--show-scope', '--get-regexp', '^(sumela\.baserefs|init\.defaultbranch)$')
    if ($r.ExitCode -gt 1) { Write-WikiErr ('git config failed (exit ' + $r.ExitCode + ') reading sumela.baseRefs'); return $false }
    $script:WikiBasesConfigured = ''
    $script:WikiBasesHaveConfig = $false
    $def = ''
    foreach ($line in (Get-WikiTextLines $r.Out)) {
        if ($line.Length -eq 0) { continue }
        $t = $line.IndexOf([char]9)
        if ($t -lt 0) { $scope = $line; $rest = $line } else { $scope = $line.Substring(0, $t); $rest = $line.Substring($t + 1) }
        $s = $rest.IndexOf(' ')
        if ($s -lt 0) { $key = $rest; $val = '' } else { $key = $rest.Substring(0, $s); $val = $rest.Substring($s + 1) }
        if ([string]::Equals($key, 'sumela.baserefs', $script:WikiOrd)) {
            if ([string]::Equals($scope, 'local', $script:WikiOrd)) { $script:WikiBasesConfigured = $val; $script:WikiBasesHaveConfig = $true }
        } elseif ([string]::Equals($key, 'init.defaultbranch', $script:WikiOrd)) { $def = $val }
    }
    $script:WikiBasesDef = ''
    if ($def -and (Test-WikiBaseName $def) -and -not $def.StartsWith('refs/', $script:WikiOrd)) { $script:WikiBasesDef = $def }
    $names = New-Object System.Collections.Generic.List[string]
    foreach ($n in $script:WikiBasesConfigured.Split([char[]]@([char]32, [char]9, [char]10, [char]13, [char]11, [char]12), [StringSplitOptions]::RemoveEmptyEntries)) {
        if (Test-WikiBaseName $n) { $names.Add($n) }
        else { Write-WikiNotice 'base-malformed' ('sumela.baseRefs holds ''' + (ConvertTo-WikiSafe $n) + ''', which cannot name a branch; it is skipped. bases --detect proposes a list; bases --write records one') }
    }
    if (-not (Read-WikiBasesRefs $names.ToArray())) { return $false }
    $refs = New-Object System.Collections.Generic.List[string]
    $shown = New-Object System.Collections.Generic.List[string]
    $skipped = New-Object System.Collections.Generic.List[string]
    $seen = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)
    foreach ($n in $names) {
        $hit = Find-WikiBaseRef $n
        if ($null -eq $hit) {
            $skipped.Add($n)
            Write-WikiNotice 'base-missing' ('sumela.baseRefs names ' + (ConvertTo-WikiSafe $n) + ', which is not a branch here (deleted, pruned, or not fetched yet); it is skipped. bases --detect proposes a new list; bases --write records it')
            continue
        }
        if ($seen.Contains($hit)) { continue }
        if ($refs.Count -ge 10) {
            $skipped.Add($n)
            Write-WikiNotice 'base-too-many' ('sumela.baseRefs names more than 10 bases; the first 10 are used and ' + (ConvertTo-WikiSafe $n) + ' is skipped')
            continue
        }
        [void]$seen.Add($hit)
        $refs.Add($hit); $shown.Add($n)
    }
    $script:WikiBasesSkipped = [string]::Join(' ', $skipped.ToArray())
    # The fallback chain
    $map = $script:WikiBasesRefMap
    $fbRef = $null; $fbName = $null
    if ($map.ContainsKey('refs/remotes/origin/HEAD')) {
        $sym = $map['refs/remotes/origin/HEAD']
        if ($sym) { $fb = 'origin/HEAD (= ' + (Get-WikiShortRef $sym) + ')'; $fbRef = $sym } else { $fb = 'origin/HEAD'; $fbRef = 'refs/remotes/origin/HEAD' }
        $fbName = 'origin/HEAD'
    } else { $fb = 'origin/HEAD (missing)' }
    foreach ($c in @('main', 'master')) {
        $k = 'refs/remotes/origin/' + $c
        if ($map.ContainsKey($k)) {
            $fb += ', origin/' + $c
            if ($null -eq $fbRef) { $s2 = $map[$k]; if ($s2) { $fbRef = $s2 } else { $fbRef = $k }; $fbName = 'origin/' + $c }
        } else { $fb += ', origin/' + $c + ' (missing)' }
    }
    $found = $null
    $locals = @()
    if ($script:WikiBasesDef) { $locals += $script:WikiBasesDef }
    $locals += @('main', 'master')
    foreach ($c in $locals) { if ($map.ContainsKey('refs/heads/' + $c)) { $found = $c; break } }
    if ($null -ne $found) {
        $fb += ', ' + $found + ' (the local default branch)'
        if ($null -eq $fbRef) { $fbRef = 'refs/heads/' + $found; $fbName = $found }
    } else { $fb += ', the local default branch (missing)' }
    $script:WikiBasesFallback = $fb
    if ($refs.Count -gt 0) { $script:WikiBaseSource = 'configured' }
    elseif ($null -ne $fbRef) { $script:WikiBaseSource = 'fallback'; $refs.Add($fbRef); $shown.Add($fbName) }
    else { $script:WikiBaseSource = 'none' }
    $script:WikiBaseRefs = $refs.ToArray()
    $script:WikiBaseNames = $shown.ToArray()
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
    $script:WikiHeadRef = ''; $script:WikiHeadOnBase = $false; $script:WikiHeadBase = ''; $script:WikiHeadBaseName = ''
    $script:WikiHeadBaseHow = 'none'; $script:WikiHeadBaseCounts = ''
    $r = Invoke-WikiTopGit @('symbolic-ref', '-q', 'HEAD')
    if ($r.ExitCode -eq 0) {
        if (@($r.Err).Count -gt 0) { Write-WikiGitErr $r }
        $h = [string]$r.Out
        if ($h.StartsWith('refs/heads/', $script:WikiOrd) -and $h.Length -gt 11) { $script:WikiHeadRef = $h }
    } elseif ($r.ExitCode -ne 1) { Write-WikiGitErr $r }
    if (-not $script:WikiFirstBase) { $script:WikiHeadDone = $true; return $true }
    $bases = $script:WikiBaseRefs
    $nb = $bases.Length
    if (-not $script:WikiHeadRef) {
        $script:WikiHeadBase = $script:WikiFirstBase; $script:WikiHeadBaseHow = 'detached'
    } else {
        $headRef = $script:WikiHeadRef
        $branch = $headRef.Substring(11)
        foreach ($b in $bases) {
            if ([string]::Equals($b, $headRef, $script:WikiOrd)) { $script:WikiHeadOnBase = $true; continue }
            $suffix = '/' + $branch
            if ($b.StartsWith('refs/remotes/', $script:WikiOrd) -and $b.EndsWith($suffix, $script:WikiOrd) -and ($b.Length -gt 13 + $suffix.Length)) {
                $rem = $b.Substring(13, $b.Length - 13 - $suffix.Length)
                if ($rem.IndexOf('/') -lt 0) { $script:WikiHeadOnBase = $true }
            }
        }
        $lines = [string[]]@()
        $ab = $false
        if ((-not $script:WikiHeadOnBase) -and ($nb -gt 1) -and -not [string]::Equals($script:WikiAB, 'no', $script:WikiOrd)) {
            $q = Invoke-WikiTopGit (@('for-each-ref', '--format=%(refname)%09%(upstream)%09%(ahead-behind:HEAD)') + $bases + @($headRef))
            if ($q.ExitCode -eq 0) { $script:WikiAB = 'yes'; $ab = $true; $lines = Get-WikiTextLines $q.Out }
            else { $script:WikiAB = 'no' }     # git before 2.41 (or an unborn HEAD): rev-list --count below
        }
        if ((-not $ab) -and (-not $script:WikiHeadOnBase)) {
            $q = Invoke-WikiBasesGit @('for-each-ref', '--format=%(refname)%09%(upstream)', $headRef)
            if ($q.ExitCode -ne 0) { Write-WikiErr ('git for-each-ref failed (reading the upstream of ' + (ConvertTo-WikiSafe $branch) + ')'); return $false }
            $lines = Get-WikiTextLines $q.Out
        }
        foreach ($l in $lines) {
            $f = $l.Split([char]9)
            if (-not [string]::Equals($f[0], $headRef, $script:WikiOrd)) { continue }
            if (($f.Length -ge 2) -and $f[1] -and ($bases -ccontains $f[1])) { $script:WikiHeadOnBase = $true }
        }
        if ($script:WikiHeadOnBase) {
            $script:WikiHeadBase = $script:WikiFirstBase; $script:WikiHeadBaseHow = 'base-checkout'
        } elseif ($nb -eq 1) {
            $script:WikiHeadBase = $script:WikiFirstBase; $script:WikiHeadBaseHow = 'only'
        } else {
            $best = $null; $bestN = 0
            $counts = New-Object System.Collections.Generic.List[string]
            foreach ($b in $bases) {
                $n = ''
                if ($ab) {
                    foreach ($l in $lines) {
                        $f = $l.Split([char]9)
                        if ([string]::Equals($f[0], $b, $script:WikiOrd) -and ($f.Length -ge 3)) { $s = $f[2]; $i = $s.IndexOf(' '); if ($i -ge 0) { $n = $s.Substring($i + 1) } else { $n = $s } }
                    }
                } else {
                    $q = Invoke-WikiBasesGit @('rev-list', '--count', ($b + '..HEAD'))
                    if ($q.ExitCode -eq 0) { $n = [string]$q.Out } else { $n = '' }
                }
                if (-not ($n -cmatch '\A[0-9]+\z')) { $n = '?' }
                $counts.Add((Get-WikiBaseNameOf $b) + ' ' + $n)
                if ($n -ceq '?') { continue }
                $v = [long]$n
                if (($null -eq $best) -or ($v -lt $bestN)) { $best = $b; $bestN = $v }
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

function Get-WikiUnixNow { return [DateTimeOffset]::UtcNow.ToUnixTimeSeconds() }

function Get-WikiCandidateRefs {
    if ($script:WikiCandidatesDone) { return ,$script:WikiCandidates }
    if (-not (Import-WikiBases)) { return $null }
    $args2 = New-Object System.Collections.Generic.List[string]
    foreach ($x in @('for-each-ref', '--sort=-committerdate', '--format=%(refname)%09%(committerdate:unix)%09%(symref)')) { $args2.Add($x) }
    foreach ($b in $script:WikiBaseRefs) { $args2.Add('--no-merged=' + $b) }
    $args2.Add('refs/heads'); $args2.Add('refs/remotes')
    $r = Invoke-WikiBasesGit $args2.ToArray()
    if ($r.ExitCode -ne 0) { Write-WikiErr 'git for-each-ref failed (listing the refs merged into no base)'; return $null }
    $cut = (Get-WikiUnixNow) - 30 * 86400
    $out = New-Object System.Collections.Generic.List[string]
    $seen = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)
    foreach ($b in $script:WikiBaseRefs) { if ($seen.Add($b)) { $out.Add($b) } }
    $k = 0
    foreach ($l in (Get-WikiTextLines $r.Out)) {
        $f = $l.Split([char]9)
        if (($f.Length -lt 3) -or ($f[0].Length -eq 0) -or ($f[2].Length -ne 0) -or $seen.Contains($f[0])) { continue }
        $t = 0L
        if (-not [long]::TryParse($f[1], [Globalization.NumberStyles]::Integer, [Globalization.CultureInfo]::InvariantCulture, [ref]$t)) { $t = 0L }
        if ($t -lt $cut) { break }
        [void]$seen.Add($f[0]); $out.Add($f[0]); $k++
        if ($k -eq 40) { break }
    }
    $script:WikiCandidates = $out.ToArray()
    $script:WikiCandidatesDone = $true
    return ,$script:WikiCandidates
}

function Test-WikiCopyPath([string]$Path) {
    # _wiki_copy_path_ok
    if (($Path.Length -eq 0) -or ($Path -cmatch '[\x00-\x1F\x7F]') -or ($Path -cmatch '\A(/|[A-Za-z]:)') -or
        ($Path -cmatch '\A\.\.(/|\z)') -or ($Path -cmatch '/\.\.(/|\z)')) {
        Write-WikiErr ('''' + (ConvertTo-WikiSafe $Path) + ''' is not a path relative to the wiki directory')
        return $false
    }
    return $true
}

function Get-WikiWorktreeCopies([string]$Rel) {
    $r = Invoke-WikiBasesGit @('worktree', 'list', '--porcelain')
    if ($r.ExitCode -ne 0) { Write-WikiErr 'git worktree list failed'; return $null }
    $out = New-Object System.Collections.Generic.List[string]
    foreach ($l in (Get-WikiTextLines $r.Out)) {
        if (-not $l.StartsWith('worktree ', $script:WikiOrd) -or $l.Length -le 9) { continue }
        $f = $l.Substring(9) + '/' + $script:WikiTopRel + '/' + $Rel
        if (Test-WikiRegularFile $f) { $out.Add($f) }
    }
    return ,($out.ToArray())
}

function Get-WikiCopySources([string]$Path) {
    if (-not (Test-WikiCopyPath $Path)) { return $null }
    $cands = Get-WikiCandidateRefs
    if ($null -eq $cands) { return $null }
    $out = New-Object System.Collections.Generic.List[string]
    if (-not $script:WikiTopRel) {
        $f = $script:WikiDir + '/' + $Path
        if (Test-WikiRegularFile $f) { $out.Add('worktree' + $script:WikiTab + $f) }
        return ,($out.ToArray())
    }
    $wts = Get-WikiWorktreeCopies $Path
    if ($null -eq $wts) { return $null }
    foreach ($f in $wts) { $out.Add('worktree' + $script:WikiTab + $f) }
    if ($cands.Length -eq 0) { return ,($out.ToArray()) }
    $sb = New-Object System.Text.StringBuilder
    foreach ($c in $cands) { [void]$sb.Append($c).Append(':').Append($script:WikiTopRel).Append('/').Append($Path).Append([char]10) }
    $r = Invoke-WikiGitRaw @('cat-file', '--batch-check=%(objecttype)') $sb.ToString()
    if (@($r.Err).Count -gt 0) { Write-WikiGitErr $r }
    if ($r.ExitCode -ne 0) { Write-WikiErr 'git cat-file --batch-check failed'; return $null }
    $types = $script:WikiUtf8.GetString($r.Out).Split([char]10)
    for ($i = 0; $i -lt $cands.Length; $i++) {
        if (($i -lt $types.Length) -and [string]::Equals($types[$i], 'blob', $script:WikiOrd)) { $out.Add('ref' + $script:WikiTab + $cands[$i]) }
    }
    return ,($out.ToArray())
}

function Add-WikiCopyLines([System.Collections.Generic.List[string]]$Into, [byte[]]$Data, [int]$Start, [int]$Count) {
    # One copy's lines, as strip_cr reads a file: split at LF, a trailing CR dropped, a leading
    # UTF-8 BOM dropped (and a first line that holds only it, a CR aside), a last line without LF
    # kept; NUL read as U+0001 (bash maps it before awk counts the bytes).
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
            $buf = New-Object byte[] $len
            [Array]::Copy($Data, $a, $buf, 0, $len)
            for ($j = 0; $j -lt $len; $j++) { if ($buf[$j] -eq 0) { $buf[$j] = 1 } }
            $Into.Add($script:WikiUtf8.GetString($buf))
        }
        $s = $next
    }
}

function Get-WikiAllCopies([string]$Path) {
    if (-not (Test-WikiCopyPath $Path)) { return $null }
    $cands = Get-WikiCandidateRefs
    if ($null -eq $cands) { return $null }
    $out = New-Object System.Collections.Generic.List[string]
    if (-not $script:WikiTopRel) {
        $f = $script:WikiDir + '/' + $Path
        if (Test-WikiRegularFile $f) { $d = [IO.File]::ReadAllBytes($f); Add-WikiCopyLines $out $d 0 $d.Length }
        return ,($out.ToArray())
    }
    $wts = Get-WikiWorktreeCopies $Path
    if ($null -eq $wts) { return $null }
    foreach ($f in $wts) { $d = [IO.File]::ReadAllBytes($f); Add-WikiCopyLines $out $d 0 $d.Length }
    if ($cands.Length -eq 0) { return ,($out.ToArray()) }
    $sb = New-Object System.Text.StringBuilder
    foreach ($c in $cands) { [void]$sb.Append($c).Append(':').Append($script:WikiTopRel).Append('/').Append($Path).Append([char]10) }
    $r = Invoke-WikiGitRaw @('cat-file', '--batch=%(objecttype) %(objectsize)') $sb.ToString()
    if (@($r.Err).Count -gt 0) { Write-WikiGitErr $r }
    if ($r.ExitCode -ne 0) { Write-WikiErr 'git cat-file --batch failed'; return $null }
    $data = $r.Out
    $pos = 0
    while ($pos -lt $data.Length) {
        $k = [Array]::IndexOf($data, [byte]10, $pos)
        if ($k -lt 0) { break }
        $head = $script:WikiUtf8.GetString($data, $pos, $k - $pos)
        $pos = $k + 1
        $m = [regex]::Match($head, '\A([a-z]+) ([0-9]+)\z')
        if (-not $m.Success) { continue }                   # "<ref>:<path> missing": no content follows
        $size = [int]$m.Groups[2].Value
        if ($pos + $size -gt $data.Length) { break }
        if ([string]::Equals($m.Groups[1].Value, 'blob', $script:WikiOrd)) { Add-WikiCopyLines $out $data $pos $size }
        $pos += $size + 1
    }
    return ,($out.ToArray())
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
        'base-checkout' { $why = 'a base checkout: the first base' }
        'only' { $why = 'the only base' }
        'nearest' { $why = 'the nearest base; commits in <base>..HEAD: ' + $script:WikiHeadBaseCounts }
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
    $heads = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)
    $cref = New-Object System.Collections.Generic.List[string]
    $ctip = New-Object System.Collections.Generic.List[string]
    $tips = New-Object 'System.Collections.Generic.SortedSet[string]' ([StringComparer]::Ordinal)
    foreach ($l in (Get-WikiTextLines $r.Out)) {
        $f = $l.Split([char]9)
        if ($f.Length -lt 4) { continue }
        if ($f[0].StartsWith('refs/heads/', $script:WikiOrd)) { [void]$heads.Add($f[0].Substring(11)); continue }
        $t = 0L
        if (-not [long]::TryParse($f[2], [Globalization.NumberStyles]::Integer, [Globalization.CultureInfo]::InvariantCulture, [ref]$t)) { $t = 0L }
        if (-not $f[0].StartsWith('refs/remotes/', $script:WikiOrd) -or ($f[3].Length -ne 0) -or ($t -lt $cut)) { continue }
        $cref.Add($f[0]); $ctip.Add($f[1]); [void]$tips.Add($f[1])
    }
    $inw = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)
    $fp = New-Object 'System.Collections.Generic.Dictionary[string,string]' ([StringComparer]::Ordinal)
    $par = New-Object 'System.Collections.Generic.Dictionary[string,string[]]' ([StringComparer]::Ordinal)
    if ($tips.Count -gt 0) {
        $sb = New-Object System.Text.StringBuilder
        foreach ($t in $tips) { [void]$sb.Append($t).Append([char]10) }
        $g = Invoke-WikiGitRaw @('rev-list', '--parents', '--timestamp', ('--max-age=' + $cut), '--stdin') $sb.ToString()
        if (@($g.Err).Count -gt 0) { Write-WikiGitErr $g }
        if ($g.ExitCode -ne 0) { Exit-WikiInternal 'git rev-list failed (walking the last 90 days)' }
        foreach ($l in $script:WikiUtf8.GetString($g.Out).Split([char]10)) {
            $f = $l.Split([char]32)
            if ($f.Length -lt 2 -or $f[1].Length -eq 0) { continue }
            $c = $f[1]
            [void]$inw.Add($c)
            $ps = New-Object string[] ($f.Length - 2)
            for ($i = 2; $i -lt $f.Length; $i++) { $ps[$i - 2] = $f[$i] }
            $par[$c] = $ps
            if ($ps.Length -ge 1) { $fp[$c] = $ps[0] }
        }
    }
    $nc = $cref.Count
    $taken = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)
    $picked = New-Object 'System.Collections.Generic.HashSet[int]'
    $order = New-Object System.Collections.Generic.List[int]
    $cm = @{}
    $bo = 0; $ba = 0
    while ($order.Count -lt 10) {
        $own = New-Object 'System.Collections.Generic.Dictionary[string,int]' ([StringComparer]::Ordinal)
        $abv = New-Object 'System.Collections.Generic.Dictionary[string,int]' ([StringComparer]::Ordinal)
        $best = -1
        for ($k = 0; $k -lt $nc; $k++) {
            if ($picked.Contains($k)) { continue }
            $t = $ctip[$k]
            if ((-not $inw.Contains($t)) -or $taken.Contains($t)) { continue }
            # seg: the untaken first-parent line from t, memoized for this round
            $stk = New-Object System.Collections.Generic.List[string]
            $c = $t
            while (($null -ne $c) -and $inw.Contains($c) -and (-not $taken.Contains($c)) -and (-not $own.ContainsKey($c))) {
                $stk.Add($c)
                if ($fp.ContainsKey($c)) { $c = $fp[$c] } else { $c = $null }
            }
            if (($null -ne $c) -and $own.ContainsKey($c)) { $o = $own[$c]; $a = $abv[$c] } else { $o = 0; $a = 0 }
            for ($j = $stk.Count - 1; $j -ge 0; $j--) {
                $x = $stk[$j]
                if ($par[$x].Length -gt 1) { $o++; $a = 0 } else { $a++ }
                $own[$x] = $o; $abv[$x] = $a
            }
            $o = $own[$t]; $a = $abv[$t]
            if (($best -lt 0) -or ($o -gt $bo) -or (($o -eq $bo) -and (($a -lt $ba) -or (($a -eq $ba) -and ([string]::CompareOrdinal($cref[$k], $cref[$best]) -lt 0))))) { $best = $k; $bo = $o; $ba = $a }
        }
        if (($best -lt 0) -or ($bo -lt 10)) { break }
        [void]$picked.Add($best); $order.Add($best)
        $mine = New-Object System.Collections.Generic.List[string]
        $c = $ctip[$best]
        while (($null -ne $c) -and $inw.Contains($c) -and (-not $taken.Contains($c))) {
            [void]$taken.Add($c)
            if ($par[$c].Length -gt 1) { $mine.Add($c) }
            if ($fp.ContainsKey($c)) { $c = $fp[$c] } else { $c = $null }
        }
        $cm[$best] = $mine.ToArray()
    }
    $chosen = $order.Count
    if ($chosen -eq 0) { return '' }
    # Containment: one walk over the window (every parent) from each chosen tip.
    $key1 = New-Object int[] $chosen
    $key2 = New-Object int[] $chosen
    for ($i = 0; $i -lt $chosen; $i++) {
        $a = $order[$i]
        $seen = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)
        $q = New-Object System.Collections.Generic.Queue[string]
        [void]$seen.Add($ctip[$a]); $q.Enqueue($ctip[$a])
        while ($q.Count -gt 0) {
            $c = $q.Dequeue()
            if (-not $par.ContainsKey($c)) { continue }
            foreach ($p in $par[$c]) { if ($inw.Contains($p) -and $seen.Add($p)) { $q.Enqueue($p) } }
        }
        $k1 = 0; $k2 = 0
        for ($j = 0; $j -lt $chosen; $j++) {
            if ($j -eq $i) { continue }
            $b = $order[$j]
            if ($seen.Contains($ctip[$b])) { $k1++ }
            foreach ($m in $cm[$b]) { if ($seen.Contains($m)) { $k2++ } }
        }
        $key1[$i] = $k1; $key2[$i] = $k2
    }
    $pos = New-Object System.Collections.Generic.List[int]
    for ($i = 0; $i -lt $chosen; $i++) { $pos.Add($i) }
    for ($i = 1; $i -lt $chosen; $i++) {          # insertion sort: key1, then key2, descending; stable
        $x = $pos[$i]; $j = $i - 1
        while (($j -ge 0) -and (($key1[$x] -gt $key1[$pos[$j]]) -or (($key1[$x] -eq $key1[$pos[$j]]) -and ($key2[$x] -gt $key2[$pos[$j]])))) {
            $pos[$j + 1] = $pos[$j]; $j--
        }
        $pos[$j + 1] = $x
    }
    $names = New-Object System.Collections.Generic.List[string]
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
