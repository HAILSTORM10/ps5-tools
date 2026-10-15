# Scan a /24 for open PS5 FTP ports to find the console after a network change.
param(
    [string]$Subnet = '',   # first three octets, e.g. 10.0.0; default: the default-route interface's
    [int[]]$Ports = @(2121, 1337, 21),
    [int]$TimeoutMs = 700
)
$ErrorActionPreference = 'Stop'

if (-not $Subnet) {
    $route = Get-NetRoute -DestinationPrefix '0.0.0.0/0' | Sort-Object RouteMetric | Select-Object -First 1
    if (-not $route) { throw "No default route; pass -Subnet" }
    $ip = (Get-NetIPAddress -InterfaceIndex $route.InterfaceIndex -AddressFamily IPv4 | Select-Object -First 1).IPAddress
    $Subnet = ($ip -split '\.')[0..2] -join '.'
}
Write-Output "Scanning $Subnet.1-254 on ports $($Ports -join ',')"

$pool = [runspacefactory]::CreateRunspacePool(1, 128)
$pool.Open()
$jobs = @()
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
        $jobs += [pscustomobject]@{ PS = $ps; H = $ps.BeginInvoke() }
    }
}
$found = @()
foreach ($j in $jobs) {
    $r = $j.PS.EndInvoke($j.H)
    if ($r) { $found += $r }
    $j.PS.Dispose()
}
$pool.Close()
$found | Sort-Object -Unique
