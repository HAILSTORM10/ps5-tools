# Upload a local directory tree to the PS5 over FTP, then verify remote sizes.
param(
    [Parameter(Mandatory=$true)][string]$LocalRoot,
    [Parameter(Mandatory=$true)][string]$RemoteRoot,
    [switch]$VerifyOnly,
    [string]$HostAddr = $env:PS5_HOST,
    [int]$Port = 2121
)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\lib\Ps5Ftp.ps1"

function Get-RemotePath([string]$full) {
    $RemoteRoot.TrimEnd('/') + '/' + $full.Substring($localRootFull.Length).TrimStart('\').Replace('\', '/')
}

$localRootFull = (Resolve-Path $LocalRoot).Path
$files = @(Get-ChildItem $localRootFull -Recurse -File)
$sw = [System.Diagnostics.Stopwatch]::StartNew()

try {
    Connect-Ps5Ftp -HostAddr $HostAddr -Port $Port

    $failed = @{}
    if (-not $VerifyOnly) {
        $dirs = @($RemoteRoot) + @(Get-ChildItem $localRootFull -Recurse -Directory | ForEach-Object { Get-RemotePath $_.FullName })
        foreach ($d in $dirs) {
            # 550 = already exists
            $r = Send-Cmd "MKD $d"
            if ($script:LastCode -ge 400 -and $script:LastCode -ne 550) { Write-Output "MKD warn $d : $r" }
        }

        foreach ($f in $files) {
            $remote = Get-RemotePath $f.FullName
            try {
                $d = Open-Data
                $r = Send-Cmd "STOR $remote"
                if ($script:LastCode -ge 400) { $d.Close(); throw "STOR failed: $r" }
                $ds = $d.GetStream()
                $fs = [System.IO.File]::OpenRead($f.FullName)
                $buf = New-Object byte[] 1048576
                try {
                    while (($n = $fs.Read($buf, 0, $buf.Length)) -gt 0) { $ds.Write($buf, 0, $n) }
                } finally { $fs.Close() }
                $ds.Flush()
                $d.Close()
                $r = Read-Resp
                if ($script:LastCode -ge 400) { throw "transfer failed: $r" }
            } catch {
                $failed[$f.FullName] = "$_"
            }
        }
    }

    # Size check. ftpsrv reports decrypted sizes for SELF files (eboot.bin, .prx),
    # so a mismatch there needs a hash check via ps5-ftp.ps1 -Action get -DisableSelf.
    $bad = @()
    foreach ($f in $files) {
        $remote = Get-RemotePath $f.FullName
        if ($failed.ContainsKey($f.FullName)) { $bad += "$remote : $($failed[$f.FullName])"; continue }
        $r = Send-Cmd "SIZE $remote"
        if ($script:LastCode -ge 400) { $bad += "$remote : SIZE failed ($r)"; continue }
        $sizeText = ($script:LastLine -replace '^\d{3}\s+', '').Trim()
        if ($sizeText -notmatch '^\d+$') { $bad += "$remote : unparsable SIZE reply: $($script:LastLine)"; continue }
        if ([long]$sizeText -ne $f.Length) {
            $bad += "$remote : remote $sizeText != local $($f.Length) (SELF file? verify with -DisableSelf)"
        }
    }
} finally {
    Close-Ps5Ftp
}

$sw.Stop()
$verb = if ($VerifyOnly) { 'Checked' } else { 'Uploaded' }
Write-Output "$verb $($files.Count) files in $([math]::Round($sw.Elapsed.TotalSeconds, 1))s; problems: $($bad.Count)"
$bad | ForEach-Object { Write-Output $_ }
