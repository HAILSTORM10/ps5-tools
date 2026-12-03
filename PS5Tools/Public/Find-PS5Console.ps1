function Find-PS5Console {
<#
.SYNOPSIS
Finds the console: known addresses first, then a scan of the local /24.

.DESCRIPTION
Probes -ExtraHosts (defaulting to PS5_HOST_FALLBACK, the console's tailscale
name - reachable wherever the console is) on the FTP ports, then scans a /24 for
open PS5 ports. Returns 'host:port' strings. Do not hard-code an address
anywhere: point PS5_HOST at what this command finds.

.PARAMETER Subnet
First three octets to scan, e.g. 10.0.0. Default: the default-route interface's
subnet.

.PARAMETER ExtraHosts
Names or addresses probed before the scan. The /24 scan can never see a console
on another network; the tailscale fallback can.

.EXAMPLE
Find-PS5Console

.EXAMPLE
Find-PS5Console -Subnet 10.0.0 -ExtraHosts 'raavivi-ps5.tailf7c6c7.ts.net'
#>
    [CmdletBinding()]
    param(
        [string]$Subnet = '',
        [string[]]$ExtraHosts = @(),
        [int[]]$Ports = @(2121, 1337, 21),
        [int]$TimeoutMs = 700
    )

    $found = @()
    if (-not $ExtraHosts -and $env:PS5_HOST_FALLBACK) { $ExtraHosts = @($env:PS5_HOST_FALLBACK) }
    if ($ExtraHosts.Count -gt 0) {
        Write-Host "Probing known hosts first: $(($ExtraHosts | Select-Object -Unique) -join ', ')"
        foreach ($hostName in ($ExtraHosts | Select-Object -Unique)) {
            foreach ($port in $Ports) {
                if (Test-PS5Port -ComputerName $hostName -Port $port -TimeoutMs $TimeoutMs) {
                    $found += "${hostName}:$port"
                }
            }
        }
    }

    if (-not $Subnet) {
        # effective metric = route metric + interface metric; VPN adapters can also own a default route
        $best = Get-NetRoute -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue | ForEach-Object {
            $interface = Get-NetIPInterface -InterfaceIndex $_.InterfaceIndex -AddressFamily IPv4 -ErrorAction SilentlyContinue
            [pscustomobject]@{ Index = $_.InterfaceIndex; Metric = $_.RouteMetric + $interface.InterfaceMetric }
        } | Sort-Object Metric | Select-Object -First 1
        if (-not $best) { throw 'No IPv4 default route; pass -Subnet' }
        $address = Get-NetIPAddress -InterfaceIndex $best.Index -AddressFamily IPv4 |
            Where-Object { $_.IPAddress -notlike '169.254.*' } | Select-Object -First 1
        if (-not $address) { throw 'Default-route interface has no usable IPv4 address; pass -Subnet' }
        $Subnet = ($address.IPAddress -split '\.')[0..2] -join '.'
    }
    if ($Subnet -notmatch '^\d{1,3}\.\d{1,3}\.\d{1,3}$') { throw '-Subnet must be three octets, e.g. 192.168.1' }
    Write-Host "Scanning $Subnet.1-254 on ports $($Ports -join ',')"

    $pool = [runspacefactory]::CreateRunspacePool(1, 128)
    $pool.Open()
    $jobs = New-Object System.Collections.Generic.List[object]
    foreach ($i in 1..254) {
        foreach ($port in $Ports) {
            $powershell = [powershell]::Create()
            $powershell.RunspacePool = $pool
            [void]$powershell.AddScript({
                param($hostName, $port, $timeout)
                $client = New-Object System.Net.Sockets.TcpClient
                try {
                    $task = $client.ConnectAsync($hostName, $port)
                    if ($task.Wait($timeout) -and $client.Connected) { return "${hostName}:$port" }
                } catch { }
                finally { $client.Close() }
                return $null
            }).AddArgument("$Subnet.$i").AddArgument($port).AddArgument($TimeoutMs)
            $jobs.Add([pscustomobject]@{ PS = $powershell; Handle = $powershell.BeginInvoke() })
        }
    }
    foreach ($job in $jobs) {
        $result = $job.PS.EndInvoke($job.Handle)
        if ($result) { $found += $result }
        $job.PS.Dispose()
    }
    $pool.Close()

    if ($found.Count -eq 0) {
        $hint = if ($ExtraHosts.Count -gt 0) { ' (fallback hosts and the /24 scan)' } else { '' }
        return "Nothing found$hint. Is the console on, and is ftpsrv in autoload?"
    }
    return ($found | Sort-Object -Unique)
}
