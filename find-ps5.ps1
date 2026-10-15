# Scan a /24 for open PS5 FTP ports to find the console after a network change.
param(
    [string]$Subnet = '',   # first three octets, e.g. 10.0.0; default: the default-route interface's
    [int[]]$Ports = @(2121, 1337, 21),
    [int]$TimeoutMs = 700
)
$ErrorActionPreference = 'Stop'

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
if ($found.Count -eq 0) { Write-Output "Nothing found. Is the console on, and is ftpsrv in autoload?" }
else { $found | Sort-Object -Unique }
