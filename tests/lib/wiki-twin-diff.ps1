# tests/lib/wiki-twin-diff.ps1 - what a failed comparison of the wiki tool's twins prints, dot-sourced
# by the tests/test_wiki_*.ps1 suites.
#
# Format-TwinDiff <bash run> <pwsh run>   (each with Out, Err and Code): the exit codes, then the first
# line of stdout and of stderr where the two differ, bash's and PowerShell's, then both outputs whole.
# The differing lines come first: the CI runner's excerpt shows only the lines right after a FAIL.
# Keep this file ASCII-only: Windows PowerShell 5.1 reads a script without a BOM as ANSI.

function Get-TwinFirstDiff([string]$Name, [string]$Sh, [string]$Ps) {
    $a = $Sh.Split([char]10); $b = $Ps.Split([char]10)
    for ($i = 0; $i -lt [Math]::Max($a.Length, $b.Length); $i++) {
        $x = '(no such line)'; if ($i -lt $a.Length) { $x = $a[$i] }
        $y = '(no such line)'; if ($i -lt $b.Length) { $y = $b[$i] }
        if ([string]::Equals($x, $y, [StringComparison]::Ordinal)) { continue }
        return "`n    $Name line $($i + 1), bash: " + $x.Replace([string][char]13, '\r') + "`n    $Name line $($i + 1), pwsh: " + $y.Replace([string][char]13, '\r')
    }
    return ''
}
function Format-TwinDiff($s, $p) {
    return ("`n    exit codes: bash $($s.Code), pwsh $($p.Code)" + (Get-TwinFirstDiff 'stdout' $s.Out $p.Out) + (Get-TwinFirstDiff 'stderr' $s.Err $p.Err) +
        "`n    bash exit $($s.Code):`n$($s.Out)$($s.Err)    pwsh exit $($p.Code):`n$($p.Out)$($p.Err)")
}
