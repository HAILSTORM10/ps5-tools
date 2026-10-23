# Shared helpers for the ps5-tools scripts. Dot-source: . "$PSScriptRoot\lib\Ps5Ftp.ps1"
# Raw-socket FTP client for ftpsrv on a jailbroken PS5 (.NET FtpWebRequest mis-parses subpaths).

function Resolve-Ps5Host([string]$HostAddr) {
    if ($HostAddr) { return $HostAddr }
    if ($env:PS5_HOST) { return $env:PS5_HOST }
    throw "No console address. Set the PS5_HOST environment variable (setx PS5_HOST <ip>), pass -HostAddr, or run find-ps5.ps1 to locate it."
}

# TcpClient.Connect has no timeout and hangs ~21 s on an absent host.
function New-TcpConnection([string]$HostAddr, [int]$Port, [int]$TimeoutMs = 5000) {
    $c = New-Object System.Net.Sockets.TcpClient
    try {
        $task = $c.ConnectAsync($HostAddr, $Port)
        if (-not $task.Wait($TimeoutMs)) { throw "timed out after $($TimeoutMs / 1000)s" }
    } catch {
        $c.Close()
        $msg = $_.Exception.GetBaseException().Message
        throw "Cannot connect to ${HostAddr}:$Port ($msg). Is the console on and the payload running?"
    }
    return $c
}

function Read-Resp {
    $line = $script:FtpReader.ReadLine()
    if ($null -eq $line) { throw "FTP connection closed" }
    $resp = @($line)
    if ($line -match '^(\d{3})-') {
        $end = "^$($matches[1]) "
        while ($true) {
            $l = $script:FtpReader.ReadLine()
            if ($null -eq $l) { break }
            $resp += $l
            if ($l -match $end) { break }
        }
    }
    $script:LastCode = [int]($resp[-1].Substring(0, 3))
    $script:LastLine = $resp[-1]
    return ($resp -join "`n")
}

function Send-Cmd([string]$cmd) {
    $script:FtpWriter.WriteLine($cmd)
    return (Read-Resp)
}

# Text of the last reply without its status code, e.g. "213 4194304" -> "4194304".
function Get-ReplyText { return ($script:LastLine -replace '^\d{3}[ -]?', '').Trim() }

# Remote file size in bytes, or $null if it does not exist. ftpsrv reports
# decrypted sizes for SELF files (eboot.bin, .prx), and answers SIZE for a
# missing path with 213 and UINT64_MAX instead of 550.
function Get-RemoteSize([string]$Remote) {
    Send-Cmd "SIZE $Remote" | Out-Null
    if ($script:LastCode -ge 400) { return $null }
    $t = Get-ReplyText
    if ($t -notmatch '^\d+$') { throw "Unparsable SIZE reply: $($script:LastLine)" }
    if ($t -eq '18446744073709551615') { return $null }
    return [long]$t
}

function Connect-Ps5Ftp([string]$HostAddr, [int]$Port = 2121, [string]$Password = '') {
    $script:FtpHost = Resolve-Ps5Host $HostAddr
    $script:FtpClient = New-TcpConnection $script:FtpHost $Port
    $script:FtpClient.ReceiveTimeout = 30000
    $script:FtpClient.SendTimeout = 30000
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
    $r = Send-Cmd "TYPE I"
    if ($script:LastCode -ge 400) { throw "TYPE I failed: $r" }
}

# Opens a passive data connection and returns the TcpClient.
function Open-Data {
    $pasv = Send-Cmd "PASV"
    if ($pasv -notmatch '\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)') { throw "PASV failed: $pasv" }
    $ip = "$($matches[1]).$($matches[2]).$($matches[3]).$($matches[4])"
    # some servers advertise 0.0.0.0 or an internal address; the control host is always reachable
    if ($ip -eq '0.0.0.0' -or $ip.StartsWith('127.')) { $ip = $script:FtpHost }
    $dport = [int]$matches[5] * 256 + [int]$matches[6]
    $d = New-TcpConnection $ip $dport
    $d.ReceiveTimeout = 60000
    $d.SendTimeout = 120000
    return $d
}

# Opens a data connection and issues a transfer command (STOR/RETR/LIST).
function Start-Transfer([string]$cmd) {
    $d = Open-Data
    $r = Send-Cmd $cmd
    if ($script:LastCode -ge 400) { $d.Close(); throw "$cmd failed: $r" }
    return $d
}

# Reads the completion reply (226) after the data connection closes.
function Complete-Transfer([string]$what) {
    $r = Read-Resp
    if ($script:LastCode -ge 400) { throw "$what failed: $r" }
}

function Send-File([string]$Local, [string]$Remote) {
    # open the local file first so a bad path never creates an empty remote file
    $fs = [System.IO.File]::OpenRead($Local)
    try {
        $d = Start-Transfer "STOR $Remote"
        try {
            $ds = $d.GetStream()
            $buf = New-Object byte[] 1048576
            [long]$total = 0
            while (($n = $fs.Read($buf, 0, $buf.Length)) -gt 0) {
                $ds.Write($buf, 0, $n)
                $total += $n
            }
            $ds.Flush()
        } finally { $d.Close() }
    } finally { $fs.Close() }
    Complete-Transfer "Upload of $Remote"
    return $total
}

function Receive-File([string]$Remote, [string]$Local) {
    $d = Start-Transfer "RETR $Remote"
    [long]$total = 0
    try {
        $ds = $d.GetStream()
        $fs = [System.IO.File]::Create($Local)
        try {
            $buf = New-Object byte[] 1048576
            while (($n = $ds.Read($buf, 0, $buf.Length)) -gt 0) {
                $fs.Write($buf, 0, $n)
                $total += $n
            }
        } finally { $fs.Close() }
    } finally { $d.Close() }
    Complete-Transfer "Download of $Remote"
    return $total
}

# RNFR/RNTO; works for files and directories on the same filesystem.
function Rename-Remote([string]$Remote, [string]$To) {
    $r = Send-Cmd "RNFR $Remote"
    if ($script:LastCode -ge 400) { throw "RNFR failed: $r" }
    $r = Send-Cmd "RNTO $To"
    if ($script:LastCode -ge 400) { throw "RNTO failed: $r" }
}

# True if the path is a directory. ftpsrv answers MKD with 550 "File exists" for an
# existing directory and SIZE with a block count, so CWD is the reliable probe.
function Test-RemoteDir([string]$Remote) {
    $r = Send-Cmd "CWD $Remote"
    $ok = $script:LastCode -lt 400
    if ($ok) { Send-Cmd "CWD /" | Out-Null }
    return $ok
}

# MKD every component of an absolute path; existing directories are fine.
function New-RemoteDir([string]$Remote) {
    $path = ''
    foreach ($part in ($Remote.Trim('/') -split '/' | Where-Object { $_ })) {
        $path += "/$part"
        $r = Send-Cmd "MKD $path"
        if ($script:LastCode -ge 400 -and -not (Test-RemoteDir $path)) {
            throw "MKD failed, $path is not a directory: $r"
        }
    }
}

function Close-Ps5Ftp {
    try { Send-Cmd "QUIT" | Out-Null } catch { }
    try { $script:FtpClient.Close() } catch { }
}
