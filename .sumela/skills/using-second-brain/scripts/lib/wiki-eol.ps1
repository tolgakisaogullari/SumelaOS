# lib/wiki-eol.ps1 - sumela-wiki.ps1 eol (R1-16), twin of lib/wiki-eol.sh, which documents it.
# Dot-sourced by the dispatcher. --check is a full twin: the same count, the same one line, the
# same refusals and exit codes. --recheckout changes files, so it runs sumela-wiki.sh through
# Git Bash (Get-GitBash; never bash from PATH on Windows) [RU-I9]. Keep this file ASCII-only.

function Get-WikiEolSpec {
    # The wiki as a pathspec from the top of the install's work tree; refuses (exit 3) as bash
    # does when there is no work tree, no wiki, or the wiki lies in another work tree [R1-16 review].
    if (-not $script:WikiTop) {
        $r = Invoke-WikiGit $script:WikiRoot @('rev-parse', '--show-toplevel') -NoHooksOff
        Write-WikiGitErr $r
        Exit-WikiRefuse ('eol: ' + (ConvertTo-WikiSafe $script:WikiRoot) + ' is not in a git work tree')
    }
    if (-not [IO.Directory]::Exists($script:WikiDir)) { Exit-WikiRefuse ('eol: no wiki directory at ' + (ConvertTo-WikiSafe $script:WikiRel) + ' (WIKI_PATH)') }
    $w = (Resolve-WikiPhysical $script:WikiDir).TrimEnd('\', '/')
    if ([string]::Equals($w, $script:WikiTop.TrimEnd('\', '/'), $script:WikiPathCase)) {
        Exit-WikiRefuse ('eol: the wiki directory ' + (ConvertTo-WikiSafe $script:WikiRel) + ' is the top of the work tree; it must be a directory of its own')
    }
    $wtop = ''
    $g = Invoke-WikiGit $w @('rev-parse', '--show-toplevel') -NoHooksOff
    if (($g.ExitCode -eq 0) -and ($g.Out.Length -gt 0)) { $wtop = (Resolve-WikiPhysical $g.Out).TrimEnd('\', '/') }
    if ((-not [string]::Equals($wtop, $script:WikiTop.TrimEnd('\', '/'), $script:WikiPathCase)) -or (-not $script:WikiTopRel)) {
        $shown = $wtop
        if (-not $shown) { $shown = 'no work tree' }
        Exit-WikiRefuse ('eol: the wiki directory ' + (ConvertTo-WikiSafe $script:WikiRel) + ' is not in this install''s work tree (' + (ConvertTo-WikiSafe $script:WikiTop) + ') but in ' + (ConvertTo-WikiSafe $shown) + ': a nested repository, a submodule or a link out of the checkout. Nothing was changed.')
    }
    return $script:WikiTopRel
}

function Get-WikiEolCrlfCount([string]$Spec) {
    # The tracked files under the wiki whose working-tree copy has a CRLF line end (w/crlf, w/mixed).
    $r = Invoke-WikiTopGit @('ls-files', '-z', '-v', '-s', '--eol', '--', $Spec)
    if ($r.ExitCode -ne 0) { Write-WikiGitErr $r; Exit-WikiInternal ('git ls-files failed under ' + (ConvertTo-WikiSafe $script:WikiRel)) }
    $n = 0
    foreach ($rec in $r.Out.Split([char]0)) {
        if ($rec.Length -eq 0) { continue }
        # "<tag> <mode> <sha> <stage><TAB><i/..> <w/..> <attr/..><TAB><path>"
        $f = $rec.Split([char]9)
        if ($f.Length -lt 3) { continue }
        $head = $f[0].Split([char]32)
        if (($head.Length -ge 4) -and -not [string]::Equals($head[3], '0', $script:WikiOrd)) { continue }   # unmerged: not counted, as bash
        $eol = $f[1].Split([char[]]@([char]32), [StringSplitOptions]::RemoveEmptyEntries)
        if ($eol.Length -lt 2) { continue }
        if ([string]::Equals($eol[1], 'w/crlf', $script:WikiOrd) -or [string]::Equals($eol[1], 'w/mixed', $script:WikiOrd)) { $n++ }
    }
    return $n
}

function Invoke-WikiEol([string[]]$Arguments) {
    $a = @($Arguments)
    if ($a.Count -ne 1) { Exit-WikiUsage 'eol takes one of --check or --recheckout' }
    $mode = [string]$a[0]
    if ([string]::Equals($mode, '--recheckout', $script:WikiOrd)) {
        return (Invoke-WikiBash @('eol', '--recheckout'))
    }
    if (-not [string]::Equals($mode, '--check', $script:WikiOrd)) { Exit-WikiUsage ("eol: unknown argument '" + (ConvertTo-WikiSafe $mode) + "' (--check or --recheckout)") }
    $spec = Get-WikiEolSpec
    Write-WikiOut ('crlf=' + (Get-WikiEolCrlfCount $spec) + $script:WikiLf)
    return 0
}
