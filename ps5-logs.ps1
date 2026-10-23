# Read the PS5's log files over FTP (filter, tail, save), or stream the live kernel log.
param(
    [string]$Log = '',            # a name from the catalogue below; -List shows them
    [string]$Remote = '',         # or any remote file path
    [string]$Pattern = '',        # regex filter, e.g. 'cd0|SCSI'
    [int]$Context = 0,            # lines around each -Pattern match
    [int]$Tail = 0,               # last N lines (after filtering)
    [string]$SaveTo = '',         # keep the downloaded file here
    [switch]$List,                # show the catalogue with remote sizes
    [switch]$Live,                # stream klogsrv (TCP 3232) instead of reading files
    [int]$Seconds = 30,           # -Live capture length
    [string]$HostAddr = $env:PS5_HOST,
    [int]$Port = 2121
)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\lib\Ps5Ftp.ps1"

# Default log locations of common payloads; kernel = the PS5SX2 helper's kernel-log
# capture, which is where drive faults (cd0 / SCSI sense) show up.
$catalogue = [ordered]@{
    'kernel'       = '/data/PCSX2/disc-tiles/kernel-log.txt'
    'boot'         = '/data/PCSX2/logs/boot.log'
    'disc-auto'    = '/data/PCSX2/logs/disc-auto.log'
    'disctile'     = '/data/PCSX2/disc-tiles/disctile.log'
    'settings'     = '/data/PCSX2/logs/settings.log'
    'installer'    = '/data/PCSX2/logs/installer.log'
    'payload-init' = '/data/PCSX2/logs/payload-init.log'
    'shadowmount'  = '/data/shadowmount/debug.log'
    'shadowmount-prev' = '/data/shadowmount/debug.log.1'
    'etahen'       = '/data/etaHEN/etaHEN.log'
    'klogsrv'      = '/data/klogsrv.log'
}

if ($Live) {
    $c = New-TcpConnection (Resolve-Ps5Host $HostAddr) 3232
    try {
        $s = $c.GetStream()
        $s.ReadTimeout = 1000
        $buf = New-Object byte[] 8192
        $total = 0
        $pending = ''
        $deadline = [DateTime]::UtcNow.AddSeconds($Seconds)
        Write-Output "[streaming klogsrv for ${Seconds}s]"
        while ([DateTime]::UtcNow -lt $deadline) {
            try { $n = $s.Read($buf, 0, $buf.Length) } catch { continue }   # read timeout: keep waiting
            if ($n -le 0) { Write-Output "[klogsrv closed the connection]"; break }
            $total += $n
            $lines = ($pending + [System.Text.Encoding]::UTF8.GetString($buf, 0, $n)) -split "`n"
            $pending = $lines[-1]
            foreach ($l in $lines[0..($lines.Count - 2)]) {
                if (-not $Pattern -or $l -match $Pattern) { Write-Output $l.TrimEnd("`r") }
            }
        }
        if ($pending -and (-not $Pattern -or $pending -match $Pattern)) { Write-Output $pending }
        # klogsrv has returned nothing while the helper's own capture was running
        if ($total -eq 0) { Write-Output "[0 bytes received. klogsrv may only serve one client; read the file copy instead: -Log kernel]" }
    } finally { $c.Close() }
    return
}

try {
    Connect-Ps5Ftp -HostAddr $HostAddr -Port $Port

    if ($List) {
        foreach ($k in $catalogue.Keys) {
            $size = Get-RemoteSize $catalogue[$k]
            $shown = if ($null -eq $size) { 'missing' } else { "$size bytes" }
            Write-Output ('{0,-16} {1,-42} {2}' -f $k, $catalogue[$k], $shown)
        }
        return
    }

    if ($Log) {
        if (-not $catalogue.Contains($Log)) { throw "Unknown -Log '$Log'. Known: $($catalogue.Keys -join ', ')" }
        $Remote = $catalogue[$Log]
    }
    if (-not $Remote) { throw "Pass -Log <name>, -Remote <path>, -List or -Live" }

    $local = if ($SaveTo) { $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($SaveTo) }
             else { [System.IO.Path]::GetTempFileName() }
    try {
        Receive-File $Remote $local | Out-Null
    } catch {
        if (-not $SaveTo) { Remove-Item -LiteralPath $local -ErrorAction SilentlyContinue }
        throw
    }
} finally {
    Close-Ps5Ftp
}

try {
    $lines = @(Get-Content -LiteralPath $local)
    if ($Pattern) {
        $lines = @(Select-String -LiteralPath $local -Pattern $Pattern -Context $Context | ForEach-Object {
            if ($Context -gt 0) { $_.Context.PreContext; $_.Line; $_.Context.PostContext; '--' } else { $_.Line }
        })
    }
    if ($Tail -gt 0 -and $lines.Count -gt $Tail) { $lines = $lines[($lines.Count - $Tail)..($lines.Count - 1)] }
    $lines
    if ($Pattern -and $lines.Count -eq 0) { Write-Output "[no lines match '$Pattern' in $Remote]" }
    if ($SaveTo) { Write-Output "[saved to $local]" }
} finally {
    if (-not $SaveTo) { Remove-Item -LiteralPath $local -ErrorAction SilentlyContinue }
}
