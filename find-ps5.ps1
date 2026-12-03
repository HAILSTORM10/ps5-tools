# Find the console after a network change: probe known hosts (PS5_HOST_FALLBACK, e.g.
# the tailscale name - reachable wherever the console is), then scan a /24 for open
# PS5 FTP ports.
param(
    [string]$Subnet = '',   # first three octets, e.g. 10.0.0; default: the default-route interface's
    [string[]]$ExtraHosts = @(),   # names/IPs to probe first; default: PS5_HOST_FALLBACK if set
    [int[]]$Ports = @(2121, 1337, 21),
    [int]$TimeoutMs = 700
)
$ErrorActionPreference = 'Stop'

$found = @()
if (-not $ExtraHosts -and $env:PS5_HOST_FALLBACK) { $ExtraHosts = @($env:PS5_HOST_FALLBACK) }
if ($ExtraHosts.Count -gt 0) {
    Write-Output "Probing known hosts first: $(($ExtraHosts | Select-Object -Unique) -join ', ')"
    foreach ($h in ($ExtraHosts | Select-Object -Unique)) {
        foreach ($p in $Ports) {
            $c = New-Object System.Net.Sockets.TcpClient
            try {
                $t = $c.ConnectAsync($h, $p)
                if ($t.Wait($TimeoutMs) -and $c.Connected) { $found += "${h}:$p" }
            } catch { } finally { $c.Close() }
        }
    }
}

if (-not $Subnet) {
    # effective metric = route metric + interface metric; VPN adapters can also own a default route
    $best = Get-NetRoute -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue | ForEach-Object {
        $if = Get-NetIPInterface -InterfaceIndex $_.InterfaceIndex -AddressFamily IPv4 -ErrorAction SilentlyContinue
        [pscustomobject]@{ Index = $_.InterfaceIndex; Metric = $_.RouteMetric + $if.InterfaceMetric }
    } | Sort-Object Metric | Select-Object -First 1
    if (-not $best) { throw "No IPv4 default route; pass -Subnet" }
    $ip = Get-NetIPAddress -InterfaceIndex $best.Index -AddressFamily IPv4 |
        Where-Object { $_.IPAddress -notlike '169.254.*' } | Select-Object -First 1
    if (-not $ip) { throw "Default-route interface has no usable IPv4 address; pass -Subnet" }
    $Subnet = ($ip.IPAddress -split '\.')[0..2] -join '.'
}
if ($Subnet -notmatch '^\d{1,3}\.\d{1,3}\.\d{1,3}$') { throw "-Subnet must be three octets, e.g. 192.168.1" }
Write-Output "Scanning $Subnet.1-254 on ports $($Ports -join ',')"

$pool = [runspacefactory]::CreateRunspacePool(1, 128)
$pool.Open()
$jobs = New-Object System.Collections.Generic.List[object]
foreach ($i in 1..254) {
    foreach ($p in $Ports) {
        $ps = [powershell]::Create()
        $ps.RunspacePool = $pool
        [void]$ps.AddScript({
            param($h, $p, $t)
            $c = New-Object System.Net.Sockets.TcpClient
            try {
                $task = $c.ConnectAsync($h, $p)
                if ($task.Wait($t) -and $c.Connected) { return "${h}:$p" }
            } catch { }
            finally { $c.Close() }
            return $null
        }).AddArgument("$Subnet.$i").AddArgument($p).AddArgument($TimeoutMs)
        $jobs.Add([pscustomobject]@{ PS = $ps; H = $ps.BeginInvoke() })
    }
}
$found = @()
foreach ($j in $jobs) {
    $r = $j.PS.EndInvoke($j.H)
    if ($r) { $found += $r }
    $j.PS.Dispose()
}
$pool.Close()
if ($found.Count -eq 0) {
    $hint = if ($ExtraHosts.Count -gt 0) { " (fallback hosts and the /24 scan)" } else { "" }
    Write-Output "Nothing found$hint. Is the console on, and is ftpsrv in autoload?"
}
else { $found | Sort-Object -Unique }
