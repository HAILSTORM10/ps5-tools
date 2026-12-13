# Pure FTP protocol parsing. No sockets here: every function takes text or a
# TextReader, so the ftpsrv quirks are unit-testable without a console.

# Reads one FTP reply from any TextReader and returns
# @{ Code = <final 3-digit code>; Line = <final line>; Text = <all lines> }.
# A multiline reply starts "213-" and ends on a line beginning "213 ".
# Throws when the connection closes before a reply arrives.
function Read-PS5FtpReply {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][System.IO.TextReader]$Reader)

    $line = $Reader.ReadLine()
    if ($null -eq $line) { throw 'FTP connection closed' }

    $lines = @($line)
    if ($line -match '^(\d{3})-') {
        $endPattern = "^$($Matches[1]) "
        while ($true) {
            $line = $Reader.ReadLine()
            if ($null -eq $line) { break }
            $lines += $line
            if ($line -match $endPattern) { break }
        }
    }

    $final = $lines[-1]
    return [pscustomobject]@{
        Code = [int]$final.Substring(0, 3)
        Line = $final
        Text = ($lines -join "`n")
    }
}

# Parses a PASV reply "227 Entering Passive Mode (h1,h2,h3,h4,p1,p2)" into the
# endpoint the server advertised. The session overrides the advertised host with
# its own control-connection host before dialing: ftpsrv advertises the IP of the
# interface it is bound to, which is unreachable when connected over tailscale
# (curl --ftp-skip-pasv-ip semantics).
function Get-PS5FtpPasvEndpoint {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string]$PasvReply)

    if ($PasvReply -notmatch '\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)') {
        throw "PASV failed: $PasvReply"
    }
    return [pscustomobject]@{
        Host = "$($Matches[1]).$($Matches[2]).$($Matches[3]).$($Matches[4])"
        Port = ([int]$Matches[5] * 256 + [int]$Matches[6])
    }
}

# Returns the remote size in bytes, or -1 when the path is missing. ftpsrv
# answers SIZE for a missing path with "213 18446744073709551615" instead of 550,
# so that sentinel maps to missing. Directory paths yield a block count and are
# the caller's problem: check Test-PS5FtpDirectory first.
function ConvertFrom-PS5FtpSizeReply {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ReplyLine,
        [Parameter(Mandatory = $true)][int]$ReplyCode
    )

    if ($ReplyCode -ge 400) { return -1 }
    $value = ($ReplyLine -replace '^\d{3}[ -]?', '').Trim()
    if ($value -notmatch '^\d+$') { throw "Unparsable SIZE reply: $ReplyLine" }
    if ($value -eq '18446744073709551615') { return -1 }
    return [long]$value
}

# Parses unix-style LIST output ("drwxrwxrwx 2 0 0 65536 Oct 18 14:02 name") into
# Name, IsDirectory and Size objects. Skips ".", "..", "total N", short lines and
# anything that is not a plain file or directory (symlinks).
function ConvertFrom-PS5FtpListing {
    [CmdletBinding()]
    param([AllowEmptyString()][string]$Listing = '')

    foreach ($line in ($Listing -split "`r?`n")) {
        if ($line -notmatch '^([d-])[rwxstST-]{9}') { continue }
        $isDirectory = $Matches[1] -eq 'd'

        $fields = $line -split '\s+', 9
        if ($fields.Count -lt 9) { continue }
        $name = $fields[8]
        if ($name -eq '.' -or $name -eq '..') { continue }

        $size = 0L
        $null = [long]::TryParse($fields[4], [ref]$size)
        [pscustomobject]@{ Name = $name; IsDirectory = $isDirectory; Size = $size }
    }
}
