# HTTP against services running on the console (pldmgr :8084, PKG Manager :8844).
#
# curl.exe is the transport on purpose: it ignores the WinINET proxy settings that
# Invoke-WebRequest honors, so a configured system proxy can never break calls to
# a LAN or tailnet address. Returns the response body, or $null when the request
# fails or times out (with the reason on the verbose stream).

function Invoke-PS5ConsoleHttp {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ComputerName,
        [Parameter(Mandatory = $true)][int]$Port,
        [ValidateSet('GET', 'POST')][string]$Method = 'GET',
        [Parameter(Mandatory = $true)][string]$Path,
        [string]$Body = '',
        [int]$TimeoutSec = 10
    )

    $url = "http://${ComputerName}:${Port}${Path}"
    $arguments = @('-s', '--max-time', "$TimeoutSec", '-X', $Method)
    if ($Body) {
        $arguments += @('-H', 'Content-Type: application/json', '--data', $Body)
    }
    $arguments += $url

    $output = & curl.exe @arguments 2>$null
    if ($LASTEXITCODE -ne 0 -or -not $output) {
        Write-Verbose "HTTP $Method $url failed (curl exit $LASTEXITCODE)"
        return $null
    }
    return ($output -join "`n")
}
