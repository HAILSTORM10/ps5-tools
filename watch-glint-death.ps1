# Watch Glint.exe's own log for PS5 stream-death events (zero stream interference:
# never connects to :7231, so it never steals the single viewer slot).
#
# Glint.exe writes a stats: line every 10 s while connected. A real stream death
# shows as starvation/reconnect lines: 'no data arrived', 'reconnecting',
# 'Cannot connect'. A plain 'disconnected' immediately followed by 'exit' is the
# app being CLOSED (App::stop + shutdown) - deliberately NOT matched here, so
# closing the viewer does not raise a false alarm (lesson of 2026-11-28).
#
# On 12.40 the working model (see .ecosystem\ps5\pc-tools.md): capture opens fresh
# after every jailbreak; a real death wedges the encoder until a console restart.
param(
    [string]$LogPath = "$env:LOCALAPPDATA\Glint\glint.log",
    [int]$SampleSeconds = 20,
    [int]$TimeoutMinutes = 180
)

$deadline = (Get-Date).AddMinutes($TimeoutMinutes)
if (-not (Test-Path $LogPath)) { Write-Output "no glint.log yet at $LogPath - open Glint.exe and connect first"; exit 1 }

$fs = Get-Item $LogPath
$pos = $fs.Length
$pattern = 'no data arrived|reconnecting|Cannot connect'
Write-Output "watching $LogPath for death lines (baseline $($pos) bytes)..."

while ((Get-Date) -lt $deadline) {
    Start-Sleep -Seconds $SampleSeconds
    $fs = Get-Item $LogPath -ErrorAction SilentlyContinue
    if (-not $fs) { continue }
    if ($fs.Length -lt $pos) { $pos = 0 }   # log rotated/truncated: reread from start
    if ($fs.Length -gt $pos) {
        $stream = [IO.File]::Open($LogPath, 'Open', 'Read', 'ReadWrite')
        try {
            $stream.Seek($pos, 'Begin') | Out-Null
            $sr = New-Object IO.StreamReader($stream)
            $new = $sr.ReadToEnd()
            $sr.Close()
        } finally { $stream.Close() }
        $pos = $fs.Length
        $hits = ($new -split "`n") | Where-Object { $_ -match $pattern }
        if ($hits) {
            Write-Output "$(Get-Date -Format 'HH:mm:ss') *** GLINT DEATH LINES DETECTED ***"
            $hits | Select-Object -First 6 | ForEach-Object { Write-Output "  $_".Trim() }
            exit 2
        }
    }
}
Write-Output 'watch cap reached with no death lines'
exit 0
