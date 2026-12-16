# Pure log-line filtering used by Get-PS5Log. No I/O: takes lines, returns lines,
# so the pattern/context/tail behaviour is unit-testable.

function Select-PS5LogLines {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][AllowEmptyCollection()][AllowEmptyString()][string[]]$Lines,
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

# The named logs Get-PS5Log knows, name -> remote path. The desktop UI fills its list from it.
function Get-PS5LogCatalogue {
    [CmdletBinding()]
    param()

    [ordered]@{
        'kernel'           = '/data/PCSX2/disc-tiles/kernel-log.txt'
        'boot'             = '/data/PCSX2/logs/boot.log'
        'disc-auto'        = '/data/PCSX2/logs/disc-auto.log'
        'disctile'         = '/data/PCSX2/disc-tiles/disctile.log'
        'settings'         = '/data/PCSX2/logs/settings.log'
        'installer'        = '/data/PCSX2/logs/installer.log'
        'payload-init'     = '/data/PCSX2/logs/payload-init.log'
        'shadowmount'      = '/data/shadowmount/debug.log'
        'shadowmount-prev' = '/data/shadowmount/debug.log.1'
        'etahen'           = '/data/etaHEN/etaHEN.log'
        'klogsrv'          = '/data/klogsrv.log'
    }
}
