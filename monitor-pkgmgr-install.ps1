# Monitor a PKG Manager (itsPLK ps5-pkg-manager, :8844) install to its verdict.
#
# Poll GET /api/status every -SampleSeconds: 'transferring' -> progress %,
# completed -> exit 0, failed -> exit 2, stalled (no byte movement for
# -StallSamples consecutive samples) -> exit 3. Cap at -MaxSamples.
param(
    [string]$HostAddr = $env:PS5_HOST,
    [int]$Port = 8844,
    [int]$SampleSeconds = 60,
    [int]$StallSamples = 5,
    [int]$MaxSamples = 240   # 240 x 60s = 4 h cap
)

$ErrorActionPreference = 'Stop'
if (-not $HostAddr) { throw "No -HostAddr and no PS5_HOST set" }

$last = -1
$same = 0
for ($i = 0; $i -lt $MaxSamples; $i++) {
    Start-Sleep -Seconds $SampleSeconds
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
