function Send-PS5Folder {
<#
.SYNOPSIS
Uploads a local directory tree to the console, then verifies remote sizes.

.DESCRIPTION
Creates the remote directory tree, uploads every file, and re-checks sizes.
Files whose remote size already matches are skipped unless -Force; -VerifyOnly
only runs the check. A failed transfer is recorded, the FTP session is rebuilt,
and the run continues, so an interrupted folder send resumes with a second call
(unchanged files are skipped). Returns a summary object with an Uploaded,
Skipped, Total, Seconds and Problems list; every problem is also written as a
warning, so `$?` is false only on a total failure to connect.

.DESCRIPTION
A size mismatch on a SELF file (eboot.bin, .prx) is ftpsrv reporting the
decrypted size, not a failed upload: confirm with Receive-PS5Item
-DisableSelfDecryption and a hash comparison.

.EXAMPLE
Send-PS5Folder -LocalRoot C:\dump\PPSA00000-app0 -RemoteRoot /data/_install/PPSA00000

.EXAMPLE
Send-PS5Folder -LocalRoot C:\dump\app0 -RemoteRoot /data/app0 -VerifyOnly
#>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$LocalRoot,
        [Parameter(Mandatory = $true)][string]$RemoteRoot,
        [switch]$VerifyOnly,
        [switch]$Force,
        [string]$ComputerName = '',
        [int]$Port = 2121,
        [string]$Password = ''
    )

    if (-not (Test-Path -LiteralPath $LocalRoot -PathType Container)) { throw "Local directory not found: $LocalRoot" }
    if (-not $RemoteRoot.StartsWith('/')) { throw "-RemoteRoot must be an absolute path, e.g. /data/PCSX2" }
    $localRootFull = (Resolve-Path -LiteralPath $LocalRoot).ProviderPath.TrimEnd('\')
    $remoteRootTrimmed = $RemoteRoot.TrimEnd('/')

    $toRemotePath = {
        param($fullName)
        return ($remoteRootTrimmed + '/' + $fullName.Substring($localRootFull.Length).TrimStart('\').Replace('\', '/'))
    }

    $files = @(Get-ChildItem -LiteralPath $localRootFull -Recurse -File)
    $stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
    $uploaded = 0
    $skipped = 0
    $problems = @()
    $failedPaths = @{}

    $session = New-PS5FtpSession -ComputerName $ComputerName -Port $Port -Password $Password
    try {
        if (-not $VerifyOnly) {
            $session.NewDirectoryTree($RemoteRoot)
            # Get-ChildItem -Recurse lists a parent before its children
            foreach ($dir in Get-ChildItem -LiteralPath $localRootFull -Recurse -Directory) {
                # 550 when it already exists
                $null = $session.Invoke("MKD $(& $toRemotePath $dir.FullName)")
            }

            foreach ($file in $files) {
                $remote = & $toRemotePath $file.FullName
                try {
                    if (-not $Force -and $session.GetSize($remote) -eq $file.Length) { $skipped++; continue }
                    $null = $session.SendFile($file.FullName, $remote)
                    $uploaded++
                } catch {
                    $failedPaths[$remote] = "$_"
                    $problems += "$remote : $_"
                    Write-Warning $problems[-1]
                    # a broken transfer leaves unread replies on the control connection; start fresh
                    $session.Close()
                    $session = New-PS5FtpSession -ComputerName $ComputerName -Port $Port -Password $Password
                }
            }
        }

        # Size check. A mismatch on a SELF file (eboot.bin, .prx) is ftpsrv reporting
        # the decrypted size; confirm with Receive-PS5Item -DisableSelfDecryption and a hash.
        foreach ($file in $files) {
            $remote = & $toRemotePath $file.FullName
            if ($failedPaths.ContainsKey($remote)) { continue }
            $size = $session.GetSize($remote)
            if ($size -lt 0) { $problems += "$remote : missing"; Write-Warning $problems[-1]; continue }
            if ($size -ne $file.Length) {
                $problems += "$remote : remote $size != local $($file.Length) (SELF file? verify with Receive-PS5Item -DisableSelfDecryption)"
                Write-Warning $problems[-1]
            }
        }
    } finally {
        $session.Close()
    }

    $stopwatch.Stop()
    return [pscustomobject]@{
        Total    = $files.Count
        Uploaded = $uploaded
        Skipped  = $skipped
        Seconds  = [math]::Round($stopwatch.Elapsed.TotalSeconds, 1)
        Problems = $problems
    }
}
