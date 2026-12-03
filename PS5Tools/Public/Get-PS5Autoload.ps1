function Get-PS5Autoload {
<#
.SYNOPSIS
Reads pldmgr's autoload list - the payload chain that arms at every jailbreak.

.DESCRIPTION
Returns the payload file names in boot order. pldmgr finds each name by
searching /data/pldmgr/payloads/.

.EXAMPLE
Get-PS5Autoload
#>
    [CmdletBinding()]
    param([string]$ComputerName = '')

    $target = Resolve-PS5Host -ComputerName $ComputerName -ProbePort 8084
    $config = Get-PS5PldmgrConfig -ComputerName $target
    if (-not $config.AUTOLOAD_LIST) { return @() }
    return @($config.AUTOLOAD_LIST -split ',')
}
