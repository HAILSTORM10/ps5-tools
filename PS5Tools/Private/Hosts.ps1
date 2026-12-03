# Console address resolution.
#
# Candidates in priority order: an explicit -ComputerName always wins and is never
# probed; otherwise PS5_HOST (the LAN address) first, then PS5_HOST_FALLBACK (the
# console's tailscale MagicDNS name, reachable wherever the console physically is).

function Get-PS5HostCandidates {
    [CmdletBinding()]
    param([string]$ComputerName)

    if ($ComputerName) { return @($ComputerName) }

    $candidates = @(@($env:PS5_HOST, $env:PS5_HOST_FALLBACK) |
        Where-Object { $_ } | Select-Object -Unique)
    if ($candidates.Count -eq 0) {
        throw 'No console address. Set the PS5_HOST environment variable (LAN) and optionally PS5_HOST_FALLBACK (tailscale name), pass -ComputerName, or run Find-PS5Console to locate it.'
    }
    return $candidates
}

function Resolve-PS5Host {
    # Returns the address to use for the console. With more than one candidate,
    # each is probed (Probe scriptblock is injectable for tests) and the first that
    # answers wins; nothing answering falls back to the primary so the caller's real
    # connect produces the error. A single candidate is returned without probing.
    [CmdletBinding()]
    param(
        [string]$ComputerName,
        [int]$ProbePort = 2121,
        [scriptblock]$Probe
    )

    # @() keeps a single candidate an array: a bare string would make [0]
    # character-index ('192.168.0.244' -> '1') instead of returning the host.
    $candidates = @(Get-PS5HostCandidates $ComputerName)
    if ($candidates.Count -eq 1) { return $candidates[0] }

    $probeCommand = if ($Probe) { $Probe } else { { param($Host1, $Port1, $TimeoutMs1) Test-PS5Port $Host1 $Port1 $TimeoutMs1 } }
    foreach ($candidate in $candidates) {
        if (& $probeCommand $candidate $ProbePort 3000) { return $candidate }
    }
    return $candidates[0]
}
