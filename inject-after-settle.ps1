# Late-load experiment: wait for the payload chain to come up and settle, inject a
# payload into the calm system via pldmgr, then measure the crash window.
#
# The 2026-11-28 finding: A53-family kstuff builds can be load-order sensitive -
# loading them into an already-settled chain (SM+ popups finished) sometimes works
# where autoload-first crashes. This automates that whole procedure.
#
# Exit: 0 stable after injection, 1 timeout/no chain, 2 chain died during settle,
# 3 crashed after injection.
param(
    [string]$HostAddr = $env:PS5_HOST,
    [Parameter(Mandatory=$true)][string]$Payload,
    [int]$SettleSeconds = 60,
    [int]$MeasureSeconds = 150,
    [int]$TimeoutMinutes = 30
)

$ErrorActionPreference = 'Stop'
if (-not $HostAddr) { throw "No -HostAddr and no PS5_HOST set" }
$deadline = (Get-Date).AddMinutes($TimeoutMinutes)

function Test-PortUp([int]$port) {
    $c = New-Object System.Net.Sockets.TcpClient
    try {
        $iar = $c.BeginConnect($HostAddr, $port, $null, $null)
        if ($iar.AsyncWaitHandle.WaitOne(300) -and $c.Connected) { return $true }
        return $false
    } catch { return $false } finally { $c.Close() }
}

Write-Output "waiting for the chain (ftpsrv :2121)..."
$ftpAt = $null
while ((Get-Date) -lt $deadline) {
    if (Test-PortUp 2121) { $ftpAt = Get-Date; break }
    Start-Sleep -Milliseconds 250
}
if (-not $ftpAt) { Write-Output 'timeout: chain never came up'; exit 1 }
Write-Output "$(Get-Date -Format 'HH:mm:ss') ftpsrv up - holding $SettleSeconds s for the chain to settle..."

while ((Get-Date) -lt $ftpAt.AddSeconds($SettleSeconds)) { Start-Sleep -Seconds 5 }
if (-not (Test-PortUp 2121) -or -not (Test-PortUp 8084)) {
    Write-Output "$(Get-Date -Format 'HH:mm:ss') chain went down during settle - aborting injection"; exit 2
}
Write-Output "$(Get-Date -Format 'HH:mm:ss') chain settled - INJECTING $Payload"

$r = curl.exe -s --max-time 10 "http://${HostAddr}:8084/loadpayload:$Payload"
Write-Output "loadpayload reply: $r"

$injectAt = Get-Date
$downStreak = 0
while (((Get-Date) - $injectAt).TotalSeconds -lt $MeasureSeconds) {
    Start-Sleep -Seconds 5
    if (Test-PortUp 8084) {
        $downStreak = 0
    } else {
        $downStreak += 5
        if ($downStreak -ge 45) {
            Write-Output "$(Get-Date -Format 'HH:mm:ss') CRASHED after injection (pldmgr down for 45 s)"
            exit 3
        }
    }
}
if (Test-PortUp 8084) {
    Write-Output "$(Get-Date -Format 'HH:mm:ss') STABLE - payload injected into settled chain, survived $MeasureSeconds s."
    exit 0
}
Write-Output 'measurement ended, console down'
exit 3
