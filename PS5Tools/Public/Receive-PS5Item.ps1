function Receive-PS5Item {
<#
.SYNOPSIS
Downloads a remote file from the console.

.DESCRIPTION
Streams the file from ftpsrv. By default ftpsrv DECRYPTS SELF files (eboot.bin,
.prx) on the way out and reports their decrypted size, so a download's hash will
not match the source. Use -DisableSelfDecryption to get the original bytes; it
must be a fresh session (it is: this command opens its own).

.PARAMETER Remote
Remote file path.

.PARAMETER Local
Local destination path.

.PARAMETER DisableSelfDecryption
Serve the original SELF bytes instead of the decrypted ones.

.EXAMPLE
Receive-PS5Item -Remote /data/PCSX2/logs/boot.log -Local $env:TEMP\boot.log

.EXAMPLE
Receive-PS5Item -Remote /user/app/PPSA00000/eboot.bin -Local .\eboot.bin -DisableSelfDecryption
#>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Remote,
        [Parameter(Mandatory = $true)][string]$Local,
        [switch]$DisableSelfDecryption,
        [string]$ComputerName = '',
        [int]$Port = 2121,
        [string]$Password = ''
    )

    # .NET resolves relative paths against the process directory, not the PowerShell location
    $LocalPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Local)

    Invoke-PS5FtpOperation -ComputerName $ComputerName -Port $Port -Password $Password -Operation {
        param($session)
        if ($DisableSelfDecryption) {
            # ftpsrv toggle, on by default: serve original SELF bytes instead of decrypting
            $null = $session.DisableSelfDecryption()
        }
        $total = $session.ReceiveFile($Remote, $LocalPath)
        return "DOWNLOAD OK $Remote -> $LocalPath ($total bytes)"
    }
}
