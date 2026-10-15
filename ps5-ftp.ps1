# FTP operations against ftpsrv on the PS5 (raw sockets, streamed transfers).
param(
    [Parameter(Mandatory=$true)][ValidateSet('list','upload','get','mkdir','delete','rmdir','stat','size')][string]$Action,
    [string]$Remote = '/',
    [string]$Local = '',
    [string]$Password = '',
    [switch]$DisableSelf,
    [string]$HostAddr = $env:PS5_HOST,
    [int]$Port = 2121
)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\lib\Ps5Ftp.ps1"

try {
    Connect-Ps5Ftp -HostAddr $HostAddr -Port $Port -Password $Password

    switch ($Action) {
        'list' {
            $d = Open-Data
            $r = Send-Cmd "LIST $Remote"
            if ($script:LastCode -ge 400) { $d.Close(); throw "LIST failed: $r" }
            $ds = $d.GetStream(); $ds.ReadTimeout = 15000
            $dr = New-Object System.IO.StreamReader($ds)
            $text = $dr.ReadToEnd()
            $d.Close()
            Read-Resp | Out-Null
            Write-Output $text.TrimEnd()
        }
        'stat' {
            $r = Send-Cmd "CWD $Remote"
            if ($script:LastCode -lt 400) { Write-Output "EXISTS DIR"; break }
            $r = Send-Cmd "SIZE $Remote"
            if ($script:LastCode -lt 400) { Write-Output "EXISTS FILE $($r -replace '[^\d]','')"; break }
            Write-Output "MISSING"
        }
        'size' {
            $r = Send-Cmd "SIZE $Remote"
            if ($script:LastCode -ge 400) { Write-Output "MISSING" } else { Write-Output ($r -replace '[^\d]','') }
        }
        'mkdir' {
            $r = Send-Cmd "MKD $Remote"
            if ($script:LastCode -ge 400) { throw "MKD failed: $r" }
            Write-Output "MKDIR OK $Remote"
        }
        'delete' {
            $r = Send-Cmd "DELE $Remote"
            if ($script:LastCode -ge 400) { throw "DELE failed: $r" }
            Write-Output "DELETE OK $Remote"
        }
        'rmdir' {
            $r = Send-Cmd "RMD $Remote"
            if ($script:LastCode -ge 400) { throw "RMD failed: $r" }
            Write-Output "RMDIR OK $Remote"
        }
        'upload' {
            if (-not $Local) { throw "-Local is required for upload" }
            $d = Open-Data
            $r = Send-Cmd "STOR $Remote"
            if ($script:LastCode -ge 400) { $d.Close(); throw "STOR failed: $r" }
            $ds = $d.GetStream()
            $fs = [System.IO.File]::OpenRead($Local)
            $buf = New-Object byte[] 1048576
            $total = 0
            try {
                while (($n = $fs.Read($buf, 0, $buf.Length)) -gt 0) {
                    $ds.Write($buf, 0, $n)
                    $total += $n
                }
            } finally { $fs.Close() }
            $ds.Flush()
            $d.Close()
            $r = Read-Resp
            if ($script:LastCode -ge 400) { throw "Upload failed: $r" }
            Write-Output "UPLOAD OK $Remote ($total bytes)"
        }
        'get' {
            if (-not $Local) { throw "-Local is required for get" }
            if ($DisableSelf) {
                # ftpsrv toggle: serve original SELF bytes instead of decrypting
                $r = Send-Cmd "SELF"
                Write-Output "SELF toggle: $r"
            }
            $d = Open-Data
            $r = Send-Cmd "RETR $Remote"
            if ($script:LastCode -ge 400) { $d.Close(); throw "RETR failed: $r" }
            $ds = $d.GetStream()
            $fs = [System.IO.File]::Create($Local)
            $buf = New-Object byte[] 1048576
            $total = 0
            try {
                while (($n = $ds.Read($buf, 0, $buf.Length)) -gt 0) {
                    $fs.Write($buf, 0, $n)
                    $total += $n
                }
            } finally { $fs.Close() }
            $d.Close()
            $r = Read-Resp
            Write-Output "DONE $total bytes ($r)"
        }
    }
} finally {
    Close-Ps5Ftp
}
