# Shared settings file, used by the desktop UI and the commands alike:
# %APPDATA%\PS5Tools\config.json -> { "Hosts": [ "<address>", ... ] }

function Get-PS5ConfigPath {
    [CmdletBinding()]
    param()
    Join-Path ([Environment]::GetFolderPath('ApplicationData')) 'PS5Tools\config.json'
}

function Read-PS5Config {
    [CmdletBinding()]
    param()

    $path = Get-PS5ConfigPath
    $hosts = @()
    if (Test-Path -LiteralPath $path) {
        try { $json = Get-Content -LiteralPath $path -Raw -Encoding UTF8 | ConvertFrom-Json }
        catch { throw "The settings file is not valid JSON: $path ($($_.Exception.Message))" }
        if ($json -and $json.Hosts) { $hosts = @($json.Hosts | ForEach-Object { "$_" }) }
    }
    return [pscustomobject]@{ Hosts = [string[]]$hosts }
}

function Write-PS5Config {
    [CmdletBinding()]
    param([AllowEmptyCollection()][string[]]$Hosts = @())

    $path = Get-PS5ConfigPath
    $folder = Split-Path -Parent $path
    if (-not (Test-Path -LiteralPath $folder)) { $null = New-Item -ItemType Directory -Path $folder -Force }
    $json = ConvertTo-Json -InputObject ([ordered]@{ Hosts = @($Hosts) })
    [System.IO.File]::WriteAllText($path, $json, (New-Object System.Text.UTF8Encoding($false)))
}

# Adds the hosts found by discovery to the FRONT of the saved list, keeping the
# previously saved ones after them. Returns the list that was written.
function Save-PS5FoundHosts {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string[]]$Found)

    $merged = @(@($Found) + @((Read-PS5Config).Hosts) | Where-Object { $_ } | Select-Object -Unique)
    Write-PS5Config -Hosts $merged
    return $merged
}
