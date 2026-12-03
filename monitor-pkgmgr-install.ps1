# Monitor a PKG Manager (itsPLK ps5-pkg-manager, :8844) install to its verdict.
#
# Poll GET /api/status every -SampleSeconds: 'transferring' -> progress %,
# completed -> exit 0, failed -> exit 2, stalled (no byte movement for
# -StallSamples consecutive samples) -> exit 3. Cap at -MaxSamples.
param(
    [string]$HostAddr = '',   # default: PS5_HOST, then PS5_HOST_FALLBACK (tailscale name)
    [int]$Port = 8844,
    [int]$SampleSeconds = 60,
    [int]$StallSamples = 5,
    [int]$MaxSamples = 240   # 240 x 60s = 4 h cap
)

$ErrorActionPreference = 'Stop'
# An explicit -HostAddr is used as given; otherwise the first address that answers the
# install port is used for the rest of the run - the console does not change networks
# mid-install, and this keeps the monitor working over tailscale when traveling.
$targets = @()
if ($HostAddr) { $targets += $HostAddr }
else { $targets += @($env:PS5_HOST, $env:PS5_HOST_FALLBACK) | Where-Object { $_ } | Select-Object -Unique }
if ($targets.Count -eq 0) { throw "No -HostAddr, no PS5_HOST and no PS5_HOST_FALLBACK set" }

function Test-Ps5Port([string]$h, [int]$p, [int]$timeoutMs = 2500) {
    $c = New-Object System.Net.Sockets.TcpClient
    try {
        $t = $c.ConnectAsync($h, $p)
        if ($t.Wait($timeoutMs) -and $c.Connected) { return $true }
    } catch { } finally { $c.Close() }
    return $false
}

$last = -1
$same = 0
for ($i = 0; $i -lt $MaxSamples; $i++) {
    Start-Sleep -Seconds $SampleSeconds
    if (-not $HostAddr) {
        foreach ($t in $targets) { if (Test-Ps5Port $t $Port) { $HostAddr = $t; break } }
        if (-not $HostAddr) {
            Write-Output "$(Get-Date -Format 'HH:mm:ss') console not reachable on $($targets -join ', ')"
            continue
        }
        Write-Output "$(Get-Date -Format 'HH:mm:ss') monitoring ${HostAddr}:${Port}"
    }
    $raw = curl.exe -s --max-time 15 "http://${HostAddr}:${Port}/api/status"
    try { $s = $raw | ConvertFrom-Json } catch { Write-Output "$(Get-Date -Format 'HH:mm:ss') bad status json: $raw"; continue }
    $ts = Get-Date -Format 'HH:mm:ss'

    if ($s.failed) {
        Write-Output "$ts FAILED error_code=$($s.error_code) status=$($s.status)"
        exit 2
    }
    if ($s.completed) {
        Write-Output "$ts COMPLETED status=$($s.status)"
        exit 0
    }
    if (-not $s.is_installing) {
        Write-Output "$ts idle - no active install"
        exit 1
    }

    $gb = [math]::Round($s.downloaded_bytes / 1GB, 1)
    Write-Output "$ts $($s.status) $([math]::Round($s.progress,1))% ($gb GiB / $([math]::Round($s.total_bytes / 1GB, 1)) GiB)"

    if ($s.downloaded_bytes -eq $last) {
        $same++
        if ($same -ge $StallSamples) { Write-Output "$ts STALLED"; exit 3 }
    } else {
        $same = 0
        $last = $s.downloaded_bytes
    }
}
Write-Output 'sample cap reached'
exit 1
