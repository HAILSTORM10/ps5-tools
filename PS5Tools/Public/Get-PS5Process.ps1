function Get-PS5Process {
<#
.SYNOPSIS
Lists the payload processes running on the console (pldmgr's processes_list).

.DESCRIPTION
Returns pldmgr's raw process list text. Use it to find a pid before
Stop-PS5Process, or to confirm a payload is actually up after a jailbreak.

.EXAMPLE
Get-PS5Process
#>
    [CmdletBinding()]
    param([string]$ComputerName = '')

    $target = Resolve-PS5Host -ComputerName $ComputerName -ProbePort 8084
    $raw = Get-PS5ProcessListRaw -ComputerName $target
    if (-not $raw) { throw "pldmgr did not answer processes_list on ${target}:8084" }
    return $raw
}
