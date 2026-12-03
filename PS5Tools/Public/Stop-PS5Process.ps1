function Stop-PS5Process {
<#
.SYNOPSIS
Kills a payload process on the console by pid (pldmgr's process_kill).

.DESCRIPTION
The process dies without a console reboot - the way to clear a port clash
(e.g. stop dpiv2 so the pkg receiver can hold 12800) or to stop a wedged
payload. This changes the console: confirm with the user first.

.EXAMPLE
Get-PS5Process; Stop-PS5Process -Id 1234
#>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][int]$Id,
        [string]$ComputerName = ''
    )

    $target = Resolve-PS5Host -ComputerName $ComputerName -ProbePort 8084
    return (Stop-PS5ProcessById -ComputerName $target -Id $Id)
}
