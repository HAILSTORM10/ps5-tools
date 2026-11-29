# Verdict watcher for a payload-chain experiment boot.
#
# Phase 0: the current session is up; wait for it to power off (user power-cycles).
# Phase 1: the new boot's pldmgr window opens; measure it:
#   - answers continuously for -StableSeconds  -> STABLE (exit 0)
#   - goes down and stays down 45 s             -> CRASHED (exit 2)
#
# Usage: arm it, then power-cycle + jailbreak. The crash window on this console
# has been ~20-40 s for bad payload chains; 150 s of continuous uptime is a pass.
param(
    [string]$HostAddr = $env:PS5_HOST,
    [int]$StableSeconds = 150,
    [int]$TimeoutMinutes = 25
)

$ErrorActionPreference = 'Stop'
if (-not $HostAddr) { throw "No -HostAddr and no PS5_HOST set" }
$deadline = (Get-Date).AddMinutes($TimeoutMinutes)

function Test-Up {
    $c = New-Object System.Net.Sockets.TcpClient
    try {
        $iar = $c.BeginConnect($HostAddr, 8084, $null, $null)
        if ($iar.AsyncWaitHandle.WaitOne(300) -and $c.Connected) { return $true }
        return $false
    } catch { return $false } finally { $c.Close() }
}

Write-Output "phase 0: waiting for current session to power off (pldmgr to go down)..."
while ((Get-Date) -lt $deadline) {
    if (-not (Test-Up)) { break }
    Start-Sleep -Milliseconds 500
}
if ((Get-Date) -ge $deadline) { Write-Output 'timeout in phase 0 - console never powered off'; exit 1 }
Write-Output "$(Get-Date -Format 'HH:mm:ss') current session is down. Waiting for the new boot (pldmgr)..."

# Small settle delay so a mid-shutdown flap does not read as the new boot.
$flapGuard = (Get-Date).AddSeconds(10)
while ((Get-Date) -lt $flapGuard) { Start-Sleep -Milliseconds 500 }

$sawBoot = $false
$bootAt = $null
$downStreak = 0
while ((Get-Date) -lt $deadline) {
    $up = Test-Up
    if ($up -and -not $sawBoot) {
        $sawBoot = $true
        $bootAt = Get-Date
        Write-Output "$(Get-Date -Format 'HH:mm:ss') BOOT: pldmgr is answering - crash window open (first $StableSeconds s)"
    }
    if ($sawBoot) {
        if ($up) { $downStreak = 0 }
        else {
            $downStreak++
            if ($downStreak -ge 45) {
                Write-Output "$(Get-Date -Format 'HH:mm:ss') CRASHED: pldmgr window closed and stayed down for 45 s"
                exit 2
            }
        }
        if (((Get-Date) - $bootAt).TotalSeconds -ge $StableSeconds) {
            Write-Output "$(Get-Date -Format 'HH:mm:ss') STABLE: chain survived $StableSeconds s."
            exit 0
        }
    }
    Start-Sleep -Seconds 1
}
Write-Output 'timeout in phase 1'
exit 1
