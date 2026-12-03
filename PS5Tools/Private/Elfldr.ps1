# elfldr (:9021) transport: validate an ELF file, then stream its bytes to the
# console and half-close. elfldr answers by closing the connection after it
# spawns the payload.

function Test-PS5ElfFile {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string]$Path)

    $stream = [System.IO.File]::OpenRead($Path)
    try {
        $magic = New-Object byte[] 4
        if ($stream.Read($magic, 0, 4) -ne 4) { return $false }
        return ($magic[0] -eq 0x7F -and $magic[1] -eq 0x45 -and $magic[2] -eq 0x4C -and $magic[3] -eq 0x46)
    } finally { $stream.Close() }
}

function Invoke-PS5ElfSend {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ComputerName,
        [int]$Port = 9021,
        [Parameter(Mandatory = $true)][string]$Path
    )

    $client = New-PS5TcpConnection -ComputerName $ComputerName -Port $Port
    try {
        $client.SendTimeout = 120000
        $stream = $client.GetStream()
        $fileStream = [System.IO.File]::OpenRead($Path)
        try {
            $buffer = New-Object byte[] 65536
            [long]$sent = 0
            while (($read = $fileStream.Read($buffer, 0, $buffer.Length)) -gt 0) {
                $stream.Write($buffer, 0, $read)
                $sent += $read
            }
            $stream.Flush()
            $client.Client.Shutdown([System.Net.Sockets.SocketShutdown]::Send)
            # elfldr answers by closing the connection after it spawns the payload
            $client.ReceiveTimeout = 5000
            try { $null = $stream.ReadByte() } catch { }
            return $sent
        } finally { $fileStream.Close() }
    } finally { $client.Close() }
}
