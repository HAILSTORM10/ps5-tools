# Send one command to the SystemStateManager payload (TCP 9112) and print its reply.
param(
    [ValidateSet('STATUS','REBOOT','SHUTDOWN','RESTMODE','EJECT','QUIT')][string]$Command = 'STATUS',
    [int]$WaitSec = 0,
    [string]$HostAddr = $env:PS5_HOST,
    [int]$Port = 9112
)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\lib\Ps5Ftp.ps1"

# ValidateSet is case-insensitive; the server's command parser may not be
$Command = $Command.ToUpperInvariant()
# EJECT blocks ~43 s on the console before answering
if ($WaitSec -le 0) { $WaitSec = if ($Command -eq 'EJECT') { 150 } else { 6 } }

$c = New-TcpConnection (Resolve-Ps5Host $HostAddr) $Port
try {
    $s = $c.GetStream()
    $s.ReadTimeout = $WaitSec * 1000
    $s.WriteTimeout = 10000
    $msg = [System.Text.Encoding]::ASCII.GetBytes($Command + "`n")
    $s.Write($msg, 0, $msg.Length)
    $s.Flush()
    Write-Output "[sent $Command, waiting up to ${WaitSec}s]"

    # read until the reply line ends, the server closes, or the timeout hits
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    $reply = New-Object System.Text.StringBuilder
    $buf = New-Object byte[] 4096
    try {
        while ($true) {
            $n = $s.Read($buf, 0, $buf.Length)
            if ($n -le 0) { break }
            [void]$reply.Append([System.Text.Encoding]::ASCII.GetString($buf, 0, $n))
            if ($reply.ToString().Contains("`n")) { break }
        }
        $timedOut = $false
    } catch {
        # read timeout surfaces as an IOException wrapped by PowerShell
        $timedOut = $true
    }
    $t = [int]$sw.Elapsed.TotalSeconds
    $text = $reply.ToString().Trim()
    if ($text) { Write-Output "REPLY after ${t}s: $text" }
    elseif ($timedOut) { Write-Output "NO REPLY after ${t}s" }
    else { Write-Output "connection closed after ${t}s without reply" }
} finally {
    $c.Close()
}
