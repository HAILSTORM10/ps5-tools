# Upload a local directory tree to the PS5 over FTP, then verify remote sizes.
# Files whose remote size already matches are skipped unless -Force.
param(
    [Parameter(Mandatory=$true)][string]$LocalRoot,
    [Parameter(Mandatory=$true)][string]$RemoteRoot,
    [switch]$VerifyOnly,
    [switch]$Force,
    [string]$HostAddr = $env:PS5_HOST,
    [int]$Port = 2121
)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\lib\Ps5Ftp.ps1"

if (-not (Test-Path -LiteralPath $LocalRoot -PathType Container)) { throw "Local directory not found: $LocalRoot" }
if (-not $RemoteRoot.StartsWith('/')) { throw "-RemoteRoot must be an absolute path, e.g. /data/PCSX2" }
$localRootFull = (Resolve-Path -LiteralPath $LocalRoot).ProviderPath.TrimEnd('\')
$remoteRootTrim = $RemoteRoot.TrimEnd('/')

function Get-RemotePath([string]$full) {
    $remoteRootTrim + '/' + $full.Substring($localRootFull.Length).TrimStart('\').Replace('\', '/')
}

$files = @(Get-ChildItem -LiteralPath $localRootFull -Recurse -File)
$sw = [System.Diagnostics.Stopwatch]::StartNew()
$uploaded = 0; $skipped = 0
$failed = @{}

try {
    Connect-Ps5Ftp -HostAddr $HostAddr -Port $Port

    if (-not $VerifyOnly) {
        New-RemoteDir $RemoteRoot
        # Get-ChildItem -Recurse lists a parent before its children
        foreach ($dir in Get-ChildItem -LiteralPath $localRootFull -Recurse -Directory) {
            Send-Cmd "MKD $(Get-RemotePath $dir.FullName)" | Out-Null   # 550 when it already exists
        }

        foreach ($f in $files) {
            $remote = Get-RemotePath $f.FullName
            try {
                if (-not $Force -and (Get-RemoteSize $remote) -eq $f.Length) { $skipped++; continue }
                Send-File $f.FullName $remote | Out-Null
                $uploaded++
            } catch {
                $failed[$f.FullName] = "$_"
                # a broken transfer leaves unread replies on the control connection; start fresh
                Close-Ps5Ftp
                Connect-Ps5Ftp -HostAddr $HostAddr -Port $Port
            }
        }
    }

    # Size check. A mismatch on a SELF file (eboot.bin, .prx) is ftpsrv reporting the
    # decrypted size; confirm with ps5-ftp.ps1 -Action get -DisableSelf and a hash.
    $bad = @()
    foreach ($f in $files) {
        $remote = Get-RemotePath $f.FullName
        if ($failed.ContainsKey($f.FullName)) { $bad += "$remote : $($failed[$f.FullName])"; continue }
        $size = Get-RemoteSize $remote
        if ($null -eq $size) { $bad += "$remote : missing"; continue }
        if ($size -ne $f.Length) { $bad += "$remote : remote $size != local $($f.Length) (SELF file? verify with -DisableSelf)" }
    }
} finally {
    Close-Ps5Ftp
}

$sw.Stop()
$secs = [math]::Round($sw.Elapsed.TotalSeconds, 1)
if ($VerifyOnly) { Write-Output "Checked $($files.Count) files in ${secs}s; problems: $($bad.Count)" }
else { Write-Output "Uploaded $uploaded, skipped $skipped unchanged, of $($files.Count) files in ${secs}s; problems: $($bad.Count)" }
$bad | ForEach-Object { Write-Output $_ }
if ($bad.Count -gt 0) { exit 1 }
