function Get-PS5Config {
<#
.SYNOPSIS
Shows the saved console addresses and where they come from.

.DESCRIPTION
Returns Hosts (saved in the settings file), EnvironmentHosts (PS5_HOST and
PS5_HOST_FALLBACK when set) and Path (the settings file). The desktop UI and the
commands share this file. Environment hosts are tried first, then Hosts.

.EXAMPLE
Get-PS5Config
#>
    [CmdletBinding()]
    param()

    [pscustomobject]@{
        Hosts            = [string[]]@((Read-PS5Config).Hosts)
        EnvironmentHosts = [string[]]@(@($env:PS5_HOST, $env:PS5_HOST_FALLBACK) | Where-Object { $_ })
        Path             = Get-PS5ConfigPath
    }
}
