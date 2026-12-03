function Get-PS5ChildItem {
<#
.SYNOPSIS
Lists a directory on the console over FTP.

.DESCRIPTION
Returns the raw LIST lines from ftpsrv (unix ls style). The console must be
jailbroken with ftpsrv running. Connects, lists, disconnects.

.PARAMETER Remote
Remote directory to list.

.PARAMETER ComputerName
Console address used exactly as given. When omitted, PS5_HOST is probed first,
then PS5_HOST_FALLBACK (the console's tailscale name), and the first address
that answers wins.

.EXAMPLE
Get-PS5ChildItem -Remote /data/homebrew

.NOTES
FTP port 2121, anonymous login. Transfers stream, so listing a large tree works.
#>
    [CmdletBinding()]
    param(
        [string]$Remote = '/',
        [string]$ComputerName = '',
        [int]$Port = 2121,
        [string]$Password = ''
    )

    return (Invoke-PS5FtpOperation -ComputerName $ComputerName -Port $Port -Password $Password -Operation {
        param($session)
        return $session.ListDirectory($Remote)
    })
}
