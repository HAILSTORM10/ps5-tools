function Watch-PS5GlintStream {
<#
.SYNOPSIS
Watches Glint.exe's own log for PS5 stream-death events. PC-local, zero stream
interference: never connects to :7231, so it never steals the single viewer slot.

.DESCRIPTION
Glint.exe writes a stats: line every 10 s while connected. A real stream death
shows as starvation/reconnect lines: 'no data arrived', 'reconnecting',
'Cannot connect'. A plain 'disconnected' immediately followed by 'exit' is the
app being CLOSED - deliberately not matched, so closing the viewer raises no
false alarm. On firmware 12.40 the capture is per-boot: a real death wedges the
encoder until a console restart.

Returns a verdict object: Verdict ('DIED', 'CLEAN-CAP', 'NO-LOG') and Hits
(the matching lines).

.EXAMPLE
$verdict = Watch-PS5GlintStream -SampleSeconds 20 -TimeoutMinutes 180
#>
    [CmdletBinding()]
    param(
        [string]$LogPath = "$env:LOCALAPPDATA\Glint\glint.log",
        [int]$SampleSeconds = 20,
        [int]$TimeoutMinutes = 180
    )

    $deadline = (Get-Date).AddMinutes($TimeoutMinutes)
    if (-not (Test-Path $LogPath)) {
        Write-Warning "no glint.log yet at $LogPath - open Glint.exe and connect first"
        return [pscustomobject]@{ Verdict = 'NO-LOG'; Hits = @() }
    }

    $file = Get-Item $LogPath
    $position = $file.Length
    $pattern = 'no data arrived|reconnecting|Cannot connect'
    Write-Host "watching $LogPath for death lines (baseline $($position) bytes)..."

    while ((Get-Date) -lt $deadline) {
        Start-Sleep -Seconds $SampleSeconds
        $file = Get-Item $LogPath -ErrorAction SilentlyContinue
        if (-not $file) { continue }
        if ($file.Length -lt $position) { $position = 0 }   # log rotated/truncated: reread from start
        if ($file.Length -gt $position) {
            $stream = [IO.File]::Open($LogPath, 'Open', 'Read', 'ReadWrite')
            try {
                $stream.Seek($position, 'Begin') | Out-Null
                $reader = New-Object IO.StreamReader($stream)
                $newText = $reader.ReadToEnd()
                $reader.Close()
            } finally { $stream.Close() }
            $position = $file.Length
            $hits = @(($newText -split "`n") | Where-Object { $_ -match $pattern })
            if ($hits) {
                Write-Host "$(Get-Date -Format 'HH:mm:ss') *** GLINT DEATH LINES DETECTED ***"
                $hits | Select-Object -First 6 | ForEach-Object { Write-Host "  $($_.Trim())" }
                return [pscustomobject]@{ Verdict = 'DIED'; Hits = $hits }
            }
        }
    }
    Write-Host 'watch cap reached with no death lines'
    return [pscustomobject]@{ Verdict = 'CLEAN-CAP'; Hits = @() }
}
