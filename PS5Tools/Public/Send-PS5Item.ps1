function Send-PS5Item {
<#
.SYNOPSIS
Uploads a local file to the console.

.DESCRIPTION
Streams the file to ftpsrv, so multi-GB packages work. Uploads are byte-exact
(only downloads pass through SELF decryption). This changes the console.

.PARAMETER Local
Local file path.

.PARAMETER Remote
Remote destination path.

.EXAMPLE
Send-PS5Item -Local G:\Emulation\roms\ps2\Game.iso -Remote /data/PCSX2/games/Game.iso
#>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Local,
        [Parameter(Mandatory = $true)][string]$Remote,
        [string]$ComputerName = '',
        [int]$Port = 2121,
        [string]$Password = ''
    )

    if (-not (Test-Path -LiteralPath $Local -PathType Leaf)) { throw "Local file not found: $Local" }
    $LocalPath = (Resolve-Path -LiteralPath $Local).ProviderPath

    Invoke-PS5FtpOperation -ComputerName $ComputerName -Port $Port -Password $Password -Operation {
        param($session)
        $total = $session.SendFile($LocalPath, $Remote)
        return "UPLOAD OK $Remote ($total bytes)"
    }
}
