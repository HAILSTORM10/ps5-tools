# Send one command to the SystemStateManager payload (TCP 9112) and print its reply.
param(
    [ValidateSet('STATUS','REBOOT','SHUTDOWN','RESTMODE','EJECT','QUIT')][string]$Command = 'STATUS',
    [int]$WaitSec = 0,
    [string]$HostAddr = $env:PS5_HOST,
    [int]$Port = 9112
)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\lib\Ps5Ftp.ps1"

# EJECT blocks ~43 s on the console before answering
if ($WaitSec -le 0) { $WaitSec = if ($Command -eq 'EJECT') { 150 } else { 6 } }

$c = New-Object System.Net.Sockets.TcpClient
try {
    try { $c.Connect((Resolve-Ps5Host $HostAddr), $Port) }
    catch { Write-Output "CONNECT FAIL: $($_.Exception.Message) (is SystemStateManager.elf running?)"; exit 1 }
    $s = $c.GetStream()
    $s.ReadTimeout = $WaitSec * 1000
    $s.WriteTimeout = $WaitSec * 1000
    $msg = [System.Text.Encoding]::ASCII.GetBytes($Command + "`n")
    $s.Write($msg, 0, $msg.Length)
    $s.Flush()

    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    $buf = New-Object byte[] 4096
    try {
        $n = $s.Read($buf, 0, $buf.Length)
        $t = [int]$sw.Elapsed.TotalSeconds
        if ($n -gt 0) { Write-Output "REPLY after ${t}s: $([System.Text.Encoding]::ASCII.GetString($buf, 0, $n).Trim())" }
        else { Write-Output "connection closed after ${t}s without reply" }
    } catch {
        Write-Output "NO REPLY after $([int]$sw.Elapsed.TotalSeconds)s"
    }
} finally {
    $c.Close()
}
