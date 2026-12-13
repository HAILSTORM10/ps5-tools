function Set-PS5Config {
<#
.SYNOPSIS
Saves the console addresses the tools should try.

.DESCRIPTION
Writes the settings file shared by the desktop UI and the commands. Addresses are
trimmed, blanks dropped and duplicates removed (order kept). An empty list clears
the saved addresses. Any address works: a LAN IP, a hostname or a Tailscale name.

.PARAMETER Hosts
Addresses, tried in order.

.EXAMPLE
Set-PS5Config -Hosts 192.168.1.50, my-ps5.example.ts.net

.EXAMPLE
Set-PS5Config -Hosts @()
#>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param([Parameter(Mandatory = $true)][AllowEmptyCollection()][AllowEmptyString()][string[]]$Hosts)

    $clean = @($Hosts | ForEach-Object { "$_".Trim() } | Where-Object { $_ } | Select-Object -Unique)
    if ($PSCmdlet.ShouldProcess((Get-PS5ConfigPath), "Save $($clean.Count) console address(es)")) {
        Write-PS5Config -Hosts $clean
    }
}
