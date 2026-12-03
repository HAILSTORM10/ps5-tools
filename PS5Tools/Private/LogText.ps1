# Pure log-line filtering used by Get-PS5Log. No I/O: takes lines, returns lines,
# so the pattern/context/tail behaviour is unit-testable.

function Select-PS5LogLines {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][AllowEmptyCollection()][string[]]$Lines,
        [string]$Pattern = '',
        [int]$Context = 0,
        [int]$Tail = 0
    )

    $result = New-Object System.Collections.Generic.List[string]
    if (-not $Pattern) {
        $result.AddRange([string[]]$Lines)
    }
    else {
        for ($i = 0; $i -lt $Lines.Count; $i++) {
            if ($Lines[$i] -match $Pattern) {
                if ($Context -gt 0) {
                    $start = [Math]::Max(0, $i - $Context)
                    for ($j = $start; $j -lt $i; $j++) { $result.Add($Lines[$j]) }
                }
                $result.Add($Lines[$i])
                if ($Context -gt 0) {
                    $end = [Math]::Min($Lines.Count - 1, $i + $Context)
                    for ($j = $i + 1; $j -le $end; $j++) { $result.Add($Lines[$j]) }
                    $result.Add('--')
                }
            }
        }
    }

    if ($Tail -gt 0 -and $result.Count -gt $Tail) {
        return $result.ToArray()[($result.Count - $Tail)..($result.Count - 1)]
    }
    return $result.ToArray()
}
