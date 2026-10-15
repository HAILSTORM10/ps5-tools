# Shared helpers for the ps5-tools scripts. Dot-source: . "$PSScriptRoot\lib\Ps5Ftp.ps1"
# Raw-socket FTP client for ftpsrv on a jailbroken PS5 (.NET FtpWebRequest mis-parses subpaths).

function Resolve-Ps5Host([string]$HostAddr) {
    if ($HostAddr) { return $HostAddr }
    if ($env:PS5_HOST) { return $env:PS5_HOST }
    throw "No console address. Set the PS5_HOST environment variable (setx PS5_HOST <ip>), pass -HostAddr, or run find-ps5.ps1 to locate it."
}

function Read-Resp {
    $line = $script:FtpReader.ReadLine()
    if ($null -eq $line) { throw "FTP connection closed" }
    $resp = @($line)
    if ($line -match '^\d{3}-') {
        while ($true) {
            $l = $script:FtpReader.ReadLine()
            if ($null -eq $l) { break }
            $resp += $l
            if ($l -match '^\d{3} ') { break }
        }
    }
    $script:LastCode = [int]($resp[-1].Substring(0,3))
    $script:LastLine = $resp[-1]
    return ($resp -join "`n")
}

function Send-Cmd([string]$cmd) {
    $script:FtpWriter.WriteLine($cmd)
    return (Read-Resp)
}

function Connect-Ps5Ftp([string]$HostAddr, [int]$Port = 2121, [string]$Password = '') {
    $script:FtpClient = New-Object System.Net.Sockets.TcpClient
    $script:FtpClient.ReceiveTimeout = 30000
    $script:FtpClient.SendTimeout = 30000
    $script:FtpClient.Connect((Resolve-Ps5Host $HostAddr), $Port)
    $stream = $script:FtpClient.GetStream()
    $stream.ReadTimeout = 60000
    $stream.WriteTimeout = 120000
    $script:FtpReader = New-Object System.IO.StreamReader($stream)
    $script:FtpWriter = New-Object System.IO.StreamWriter($stream)
    $script:FtpWriter.AutoFlush = $true
    $script:FtpWriter.NewLine = "`r`n"

    Read-Resp | Out-Null                                            # 220 banner
    $r = Send-Cmd "USER anonymous"
    if ($script:LastCode -ge 400) { throw "Login failed: $r" }
    # ftpsrv auto-logs in on USER (230); only send PASS when it asks for one
    if ($script:LastCode -ne 230) {
        $r = Send-Cmd "PASS $(if ($Password) { $Password } else { 'anonymous' })"
        if ($script:LastCode -ge 400) { throw "Login failed: $r" }
    }
    Send-Cmd "TYPE I" | Out-Null
}

# Opens a passive data connection and returns the TcpClient.
function Open-Data {
    $pasv = Send-Cmd "PASV"
    if ($pasv -match '\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)') {
        $ip = "$($matches[1]).$($matches[2]).$($matches[3]).$($matches[4])"
        $dport = [int]$matches[5] * 256 + [int]$matches[6]
        $d = New-Object System.Net.Sockets.TcpClient
        $d.ReceiveTimeout = 60000
        $d.SendTimeout = 120000
        $d.Connect($ip, $dport)
        return $d
    }
    throw "PASV failed: $pasv"
}

function Close-Ps5Ftp {
    try { Send-Cmd "QUIT" | Out-Null } catch { }
    try { $script:FtpClient.Close() } catch { }
}
