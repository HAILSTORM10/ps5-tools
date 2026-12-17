# Console address resolution.
#
# Candidates in priority order: an explicit -ComputerName always wins and is never
# probed; otherwise the known hosts (PS5_HOST, PS5_HOST_FALLBACK, then the addresses
# saved in the settings file); with none of those, the local network is scanned once
# and what is found is saved. Any address works: a LAN IP, a hostname, a Tailscale name.

# PS5_HOST, PS5_HOST_FALLBACK, then the settings file. Never throws, never scans.
function Get-PS5KnownHosts {
    [CmdletBinding()]
    param()

    $saved = @()
    try { $saved = @((Read-PS5Config).Hosts) } catch { Write-Warning $_.Exception.Message }
    return @(@($env:PS5_HOST, $env:PS5_HOST_FALLBACK) + $saved | Where-Object { $_ } | Select-Object -Unique)
}

function Get-PS5HostCandidates {
    [CmdletBinding()]
    param([string]$ComputerName)

    if ($ComputerName) { return @($ComputerName) }

    $candidates = @(Get-PS5KnownHosts)
    if ($candidates.Count -eq 0) {
        Write-Host 'No console address is set; scanning the local network...'
        $candidates = @(@(Find-PS5Console -Ports 2121 -Save) | Where-Object { $_ } |
            ForEach-Object { $_ -replace ':\d+$', '' } | Select-Object -Unique)
    }
    if ($candidates.Count -eq 0) {
        throw 'No console address is set and none was found on the local network. Turn the console on and run the jailbreak with ftpsrv, or run Set-PS5Config -Hosts <address>, set PS5_HOST, or pass -ComputerName.'
    }
    return $candidates
}

function Resolve-PS5Host {
    # Returns the address to use for the console. With more than one candidate,
    # each is probed (Probe scriptblock is injectable for tests) and the first that
    # answers wins. When none answers on a service port, the address the console's
    # FTP answers on is used, so the real connect reports "payload not running"
    # there instead of a timeout on an address the console is not on; failing
    # that, the primary. A single candidate is returned without probing.
    [CmdletBinding()]
    param(
        [string]$ComputerName,
        [int]$ProbePort = 2121,
        [scriptblock]$Probe
    )

    # @() keeps a single candidate an array: a bare string would make [0]
    # character-index ('192.168.1.50' -> '1') instead of returning the host.
    $candidates = @(Get-PS5HostCandidates $ComputerName)
    if ($candidates.Count -eq 1) { return $candidates[0] }

    $probeCommand = if ($Probe) { $Probe } else { { param($Host1, $Port1, $TimeoutMs1) Test-PS5Port $Host1 $Port1 $TimeoutMs1 } }
    foreach ($candidate in $candidates) {
        if (& $probeCommand $candidate $ProbePort 3000) { return $candidate }
    }
    if ($ProbePort -ne 2121) {
        foreach ($candidate in $candidates) {
            if (& $probeCommand $candidate 2121 3000) { return $candidate }
        }
    }
    return $candidates[0]
}
