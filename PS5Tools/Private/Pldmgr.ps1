# pldmgr (PS5 Payload Manager, :8084) client. pldmgr rewrites autoload.txt
# atomically; never hand-edit that file, always go through Set-PS5PldmgrConfig.

function Get-PS5PldmgrConfig {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string]$ComputerName)

    $raw = Invoke-PS5ConsoleHttp -ComputerName $ComputerName -Port 8084 -Method GET -Path '/get_config' -TimeoutSec 4
    if (-not $raw) { throw "pldmgr did not answer on ${ComputerName}:8084 (get_config)" }
    return ($raw | ConvertFrom-Json)
}

function New-PS5AutoloadBody {
    # The exact JSON pldmgr's set_config expects: one AUTOLOAD_LIST string, comma
    # separated, in boot order.
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string[]]$AutoloadList)

    return '{"AUTOLOAD_LIST":"' + ($AutoloadList -join ',') + '"}'
}

function Set-PS5PldmgrConfig {
    # Takes effect at the NEXT pldmgr start: a success reply only means the list
    # was accepted, and the list currently loading still finishes (or crashes) first.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ComputerName,
        [Parameter(Mandatory = $true)][string[]]$AutoloadList
    )

    $body = New-PS5AutoloadBody -AutoloadList $AutoloadList
    $raw = Invoke-PS5ConsoleHttp -ComputerName $ComputerName -Port 8084 -Method POST -Path '/set_config' -Body $body -TimeoutSec 4
    if (-not $raw) { throw "pldmgr did not accept set_config on ${ComputerName}:8084" }
    return $raw
}

function Invoke-PS5LoadPayloadByName {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ComputerName,
        [Parameter(Mandatory = $true)][string]$PayloadName
    )

    $raw = Invoke-PS5ConsoleHttp -ComputerName $ComputerName -Port 8084 -Method GET -Path "/loadpayload:$PayloadName" -TimeoutSec 10
    if ($null -eq $raw) { throw "pldmgr did not answer loadpayload:${PayloadName} on ${ComputerName}:8084" }
    return $raw
}

function Get-PS5ProcessListRaw {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string]$ComputerName)

    return (Invoke-PS5ConsoleHttp -ComputerName $ComputerName -Port 8084 -Method GET -Path '/processes_list' -TimeoutSec 10)
}

function Stop-PS5ProcessById {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ComputerName,
        [Parameter(Mandatory = $true)][int]$Id
    )

    return (Invoke-PS5ConsoleHttp -ComputerName $ComputerName -Port 8084 -Method GET -Path "/process_kill?pid=$Id" -TimeoutSec 10)
}
