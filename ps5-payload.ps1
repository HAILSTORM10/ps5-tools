# Send a payload ELF to elfldr on the PS5 (raw bytes on TCP 9021, then half-close).
param(
    [Parameter(Mandatory=$true)][string]$File,
    [string]$HostAddr = $env:PS5_HOST,
    [int]$Port = 9021
)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\lib\Ps5Ftp.ps1"

if (-not (Test-Path -LiteralPath $File -PathType Leaf)) { throw "Payload not found: $File" }
$File = (Resolve-Path -LiteralPath $File).ProviderPath
$fs = [System.IO.File]::OpenRead($File)
try {
    $magic = New-Object byte[] 4
    if ($fs.Read($magic, 0, 4) -ne 4 -or $magic[0] -ne 0x7F -or $magic[1] -ne 0x45 -or $magic[2] -ne 0x4C -or $magic[3] -ne 0x46) {
        throw "Not an ELF file: $File"
    }
    $fs.Position = 0
    $client = New-TcpConnection (Resolve-Ps5Host $HostAddr) $Port
    try {
        $client.SendTimeout = 120000
        $stream = $client.GetStream()
        $buf = New-Object byte[] 65536
        [long]$sent = 0
        while (($n = $fs.Read($buf, 0, $buf.Length)) -gt 0) {
            $stream.Write($buf, 0, $n)
            $sent += $n
        }
        $stream.Flush()
        $client.Client.Shutdown([System.Net.Sockets.SocketShutdown]::Send)
        # elfldr answers by closing the connection after it spawns the payload
        $client.ReceiveTimeout = 5000
        try { $null = $stream.ReadByte() } catch { }
    } finally { $client.Close() }
} finally { $fs.Close() }
Write-Output "SENT $File ($sent bytes) to ${HostAddr}:${Port}"
