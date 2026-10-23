# FTP operations against ftpsrv on the PS5 (raw sockets, streamed transfers).
param(
    [Parameter(Mandatory=$true)][ValidateSet('list','upload','get','mkdir','delete','rmdir','rename','stat','size')][string]$Action,
    [string]$Remote = '/',
    [string]$Local = '',
    [string]$To = '',
    [string]$Password = '',
    [switch]$DisableSelf,
    [string]$HostAddr = $env:PS5_HOST,
    [int]$Port = 2121
)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\lib\Ps5Ftp.ps1"

if ($Action -in @('upload', 'get') -and -not $Local) { throw "-Local is required for $Action" }
if ($Action -eq 'upload') {
    if (-not (Test-Path -LiteralPath $Local -PathType Leaf)) { throw "Local file not found: $Local" }
    $Local = (Resolve-Path -LiteralPath $Local).ProviderPath
}
# .NET resolves relative paths against the process directory, not the PowerShell location
if ($Action -eq 'get') { $Local = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Local) }

try {
    Connect-Ps5Ftp -HostAddr $HostAddr -Port $Port -Password $Password

    switch ($Action) {
        'list' {
            $d = Start-Transfer "LIST $Remote"
            try {
                $ds = $d.GetStream(); $ds.ReadTimeout = 15000
                $text = (New-Object System.IO.StreamReader($ds)).ReadToEnd()
            } finally { $d.Close() }
            Complete-Transfer "LIST $Remote"
            Write-Output $text.TrimEnd()
        }
        'stat' {
            Send-Cmd "CWD $Remote" | Out-Null
            if ($script:LastCode -lt 400) { Write-Output "EXISTS DIR"; break }
            $size = Get-RemoteSize $Remote
            if ($null -ne $size) { Write-Output "EXISTS FILE $size" } else { Write-Output "MISSING" }
        }
        'size' {
            $size = Get-RemoteSize $Remote
            if ($null -ne $size) { Write-Output $size } else { Write-Output "MISSING" }
        }
        'mkdir' {
            $r = Send-Cmd "MKD $Remote"
            if ($script:LastCode -ge 400) {
                if (-not (Test-RemoteDir $Remote)) { throw "MKD failed: $r" }
                Write-Output "MKDIR OK (existed) $Remote"
                break
            }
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
        'rename' {
            if (-not $To) { throw "-To is required for rename" }
            Rename-Remote $Remote $To
            Write-Output "RENAME OK $Remote -> $To"
        }
        'upload' {
            $total = Send-File $Local $Remote
            Write-Output "UPLOAD OK $Remote ($total bytes)"
        }
        'get' {
            if ($DisableSelf) {
                # ftpsrv toggle, on by default: serve original SELF bytes instead of decrypting
                $r = Send-Cmd "SELF"
                if ($script:LastCode -ge 400) { throw "SELF toggle failed: $r" }
                Write-Output "SELF toggle: $r"
            }
            $total = Receive-File $Remote $Local
            Write-Output "DOWNLOAD OK $Remote -> $Local ($total bytes)"
        }
    }
} finally {
    Close-Ps5Ftp
}
