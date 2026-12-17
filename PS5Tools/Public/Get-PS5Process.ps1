function Get-PS5Process {
<#
.SYNOPSIS
Lists the processes running on the console (pldmgr's processes_list).

.DESCRIPTION
Returns one object per process: Id, Name, MemoryMB, IsPayload. By default only
payloads and the jailbreak's daemons (pldmgr's is_daemon flag) are returned;
-All adds the console's system processes, -Raw returns pldmgr's JSON as is.
Use it to find a pid before Stop-PS5Process, or to confirm a payload is up
after a jailbreak. Several payloads run under the generic name payload.elf.

.EXAMPLE
Get-PS5Process

.EXAMPLE
Get-PS5Process -All | Sort-Object MemoryMB -Descending | Select-Object -First 10
#>
    [CmdletBinding()]
    param(
        [string]$ComputerName = '',
        [switch]$All,
        [switch]$Raw
    )

    $target = Resolve-PS5Host -ComputerName $ComputerName -ProbePort 8084
    $text = Get-PS5ProcessListRaw -ComputerName $target
    if (-not $text) { throw "pldmgr did not answer processes_list on ${target}:8084" }
    if ($Raw) { return $text }
    $processes = @(ConvertFrom-PS5ProcessList -Json $text)
    if (-not $All) { $processes = @($processes | Where-Object IsPayload) }
    return $processes
}
