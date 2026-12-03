function Send-PS5Elf {
<#
.SYNOPSIS
Sends a payload ELF to elfldr on the console (TCP 9021) and loads it now.

.DESCRIPTION
Validates the ELF magic, streams the raw bytes and half-closes; elfldr spawns
the payload and closes the connection. This loads a payload that is not
installed in pldmgr - payloads already on the console load faster with
Invoke-PS5Payload. This changes the console: confirm with the user first.

.PARAMETER File
Local path to the .elf.

.EXAMPLE
Send-PS5Elf -File .\payloads\lpz_framegen.elf
#>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$File,
        [string]$ComputerName = '',
        [int]$Port = 9021
    )

    if (-not (Test-Path -LiteralPath $File -PathType Leaf)) { throw "Payload not found: $File" }
    $filePath = (Resolve-Path -LiteralPath $File).ProviderPath
    if (-not (Test-PS5ElfFile -Path $filePath)) { throw "Not an ELF file: $filePath" }

    $target = Resolve-PS5Host -ComputerName $ComputerName -ProbePort 2121
    $sent = Invoke-PS5ElfSend -ComputerName $target -Port $Port -Path $filePath
    return "SENT $filePath ($sent bytes) to ${target}:${Port}"
}
