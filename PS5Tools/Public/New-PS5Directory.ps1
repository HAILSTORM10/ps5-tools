function New-PS5Directory {
<#
.SYNOPSIS
Creates a directory (and every missing parent) on the console.

.DESCRIPTION
Implements mkdir -p semantics: every component of an absolute path is created,
existing directories are not an error.

.EXAMPLE
New-PS5Directory -Remote /data/ps5-lsfg
#>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Remote,
        [string]$ComputerName = '',
        [int]$Port = 2121,
        [string]$Password = ''
    )

    Invoke-PS5FtpOperation -ComputerName $ComputerName -Port $Port -Password $Password -Operation {
        param($session)
        $session.NewDirectoryTree($Remote)
        return "MKDIR OK $Remote"
    }
}
