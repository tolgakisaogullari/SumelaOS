# lib/wiki-eol.ps1 - sumela-wiki.ps1 eol (R1-16), twin of lib/wiki-eol.sh, which documents it.
# Dot-sourced by the dispatcher. --check is a full twin: the same count, the same one line, the
# same exit codes. --recheckout changes files, so it runs sumela-wiki.sh through Git Bash
# (Get-GitBash; never bash from PATH on Windows) [RU-I9]. Keep this file ASCII-only.

function Get-WikiEolTop {
    # The top of the work tree that holds the install read, and the wiki as a pathspec from it.
    $r = Invoke-WikiGit $script:WikiRoot @('rev-parse', '--show-toplevel')
    if (($r.ExitCode -ne 0) -or ($r.Out.Length -eq 0)) {
        Write-WikiGitErr $r
        Exit-WikiRefuse ('eol: ' + $script:WikiRoot.Replace('\', '/') + ' is not in a git work tree')
    }
    $top = $r.Out
    if (-not [IO.Directory]::Exists($script:WikiDir)) { Exit-WikiRefuse ('eol: no wiki directory at ' + $script:WikiRel + ' (WIKI_PATH)') }
    $p = Invoke-WikiGit $script:WikiDir @('rev-parse', '--show-prefix')
    if ($p.ExitCode -ne 0) {
        Write-WikiGitErr $p
        Exit-WikiRefuse ('eol: the wiki directory ' + $script:WikiRel + ' is not in the work tree of ' + $script:WikiRoot.Replace('\', '/'))
    }
    $spec = $p.Out
    if ($spec.EndsWith('/', $script:WikiOrd)) { $spec = $spec.Substring(0, $spec.Length - 1) }
    if ($spec.Length -eq 0) { Exit-WikiRefuse ('eol: the wiki directory ' + $script:WikiRel + ' is the top of the work tree; it must be a directory of its own') }
    return [pscustomobject]@{ Top = $top; Spec = $spec }
}

function Get-WikiEolCrlfCount($Where) {
    # The tracked files under the wiki whose working-tree copy has a CRLF line end (w/crlf, w/mixed).
    $r = Invoke-WikiGit $Where.Top @('ls-files', '-z', '-v', '-s', '--eol', '--', $Where.Spec) -Literal
    if ($r.ExitCode -ne 0) { Write-WikiGitErr $r; Exit-WikiInternal ('git ls-files failed under ' + $script:WikiRel) }
    $n = 0
    foreach ($rec in $r.Out.Split([char]0)) {
        if ($rec.Length -eq 0) { continue }
        # "<tag> <mode> <sha> <stage><TAB><i/..> <w/..> <attr/..><TAB><path>"
        $f = $rec.Split([char]9)
        if ($f.Length -lt 3) { continue }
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
    if (-not [string]::Equals($mode, '--check', $script:WikiOrd)) { Exit-WikiUsage ("eol: unknown argument '" + $mode + "' (--check or --recheckout)") }
    $where = Get-WikiEolTop
    Write-WikiOut ('crlf=' + (Get-WikiEolCrlfCount $where) + $script:WikiLf)
    return 0
}
