# Flash pldmgr's AUTOLOAD_LIST in the brief window of a boot that is crash-looping.
#
# For a console whose payload deployment crash-loops (e.g. an A53-family kstuff build
# panicking ~20-40 s in): pldmgr answers within seconds of the jailbreak, BEFORE the
# crash lands. This polls :8084 fast and POSTs set_config with -List the instant the
 # window opens; the change takes effect at the NEXT pldmgr start, so the current
# cycle still dies once, and the next power-cycle boots the new list.
#
# Proven 2026-11-28 (four consecutive recoveries from kstuff crash-loops on fw 12.40).
# Do NOT hand-edit autoload.txt instead: pldmgr must rewrite it, and \r or commas break it.
param(
    [string]$HostAddr = '',   # default: PS5_HOST, then PS5_HOST_FALLBACK (tailscale name)
    # Default: the month-proven daily profile (kstuff.elf 1.6.7 first).
    [string]$List = 'kstuff.elf,ShadowMountPlus_1.7-beta5fix1.elf,PS5SXHelper.elf,PS5SX2Installer.elf,nanodns.elf,BackPork_0.1.elf,ftpsrv_v0.21.1.elf,garlic-savemgr_v1.13.1.elf,elf-arsenal.elf,elfldr_v0.26.elf,tailscale.elf',
    [int]$TimeoutMinutes = 30
)

$ErrorActionPreference = 'Stop'
# An explicit -HostAddr is used as given; otherwise probe every known address so the
# window is caught whether the console is on the LAN or over tailscale.
$targets = @()
if ($HostAddr) { $targets += $HostAddr }
else { $targets += @($env:PS5_HOST, $env:PS5_HOST_FALLBACK) | Where-Object { $_ } | Select-Object -Unique }
if ($targets.Count -eq 0) { throw "No -HostAddr, no PS5_HOST and no PS5_HOST_FALLBACK set" }
$deadline = (Get-Date).AddMinutes($TimeoutMinutes)
$body = '{"AUTOLOAD_LIST":"' + $List + '"}'
$bytes = [Text.Encoding]::ASCII.GetBytes($body)

Write-Output "polling pldmgr :8084 on $($targets -join ', ') (up to $TimeoutMinutes min)..."
$flashed = $false
while ((Get-Date) -lt $deadline) {
    $hit = $null
    foreach ($t in $targets) {
        $c = New-Object System.Net.Sockets.TcpClient
        try {
            $iar = $c.BeginConnect($t, 8084, $null, $null)
            if ($iar.AsyncWaitHandle.WaitOne(200) -and $c.Connected) { $hit = $t }
        } catch { } finally { $c.Close() }
        if ($hit) { break }
    }
    if (-not $hit) { Start-Sleep -Milliseconds 100; continue }
    $HostAddr = $hit
    Write-Output "$(Get-Date -Format 'HH:mm:ss.fff') pldmgr is up on $HostAddr - flashing set_config..."
    $req = [Net.HttpWebRequest]::Create("http://${HostAddr}:8084/set_config")
    $req.Method = 'POST'
    $req.ContentType = 'application/json'
    $req.Timeout = 4000
    $rs = $req.GetRequestStream()
    $rs.Write($bytes, 0, $bytes.Length)
    $rs.Close()
    try {
        $resp = $req.GetResponse()
        $sr = New-Object IO.StreamReader($resp.GetResponseStream())
        $out = $sr.ReadToEnd()
        $sr.Close(); $resp.Close()
        Write-Output "set_config reply: $out"
        $flashed = $true
    } catch { Write-Output "set_config failed: $($_.Exception.Message)" }
    break
}

if ($flashed) {
    Start-Sleep -Milliseconds 500
    try {
        $conf = (curl.exe -s --max-time 4 "http://${HostAddr}:8084/get_config")
        Write-Output "config now: $conf"
        exit 0
    } catch { exit 0 }
}
Write-Output 'window never opened within timeout'
exit 1
