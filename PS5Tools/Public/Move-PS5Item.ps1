function Move-PS5Item {
<#
.SYNOPSIS
Renames a remote file or directory.

.DESCRIPTION
RNFR/RNTO through ftpsrv. Works for files and directories on the same
filesystem, so a tree uploaded to a staging path can be moved into place
atomically - the safe install pattern (never leave a half-written title where
the ShadowMountPlus scanner picks it up).

.EXAMPLE
Move-PS5Item -Remote /data/_install/PPSA00000 -To /data/homebrew/PPSA00000
#>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Remote,
        [Parameter(Mandatory = $true)][string]$To,
        [string]$ComputerName = '',
        [int]$Port = 2121,
        [string]$Password = ''
    )

    Invoke-PS5FtpOperation -ComputerName $ComputerName -Port $Port -Password $Password -Operation {
        param($session)
        $session.Move($Remote, $To)
        return "RENAME OK $Remote -> $To"
    }
}
