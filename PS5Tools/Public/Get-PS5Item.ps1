function Get-PS5Item {
<#
.SYNOPSIS
Tests whether a remote path exists, and what it is.

.DESCRIPTION
Returns an object with RemotePath, Type ('Directory', 'File' or 'Missing') and
Size (bytes for files, $null otherwise). Directory detection goes through CWD
because ftpsrv answers MKD with 550 for existing directories and SIZE for a
directory with a block count. A file's SIZE is the decrypted size for SELF files
(eboot.bin, .prx) - compare hashes only after Receive-PS5Item -DisableSelfDecryption.

.PARAMETER Remote
Remote path to test.

.EXAMPLE
(Get-PS5Item -Remote /data/PCSX2/logs/boot.log).Size

.EXAMPLE
Get-PS5Item -Remote /data/pldmgr/payloads
#>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Remote,
        [string]$ComputerName = '',
        [int]$Port = 2121,
        [string]$Password = ''
    )

    return (Invoke-PS5FtpOperation -ComputerName $ComputerName -Port $Port -Password $Password -Operation {
        param($session)
        if ($session.TestDirectory($Remote)) {
            return [pscustomobject]@{ RemotePath = $Remote; Type = 'Directory'; Size = $null }
        }
        $size = $session.GetSize($Remote)
        if ($size -ge 0) {
            return [pscustomobject]@{ RemotePath = $Remote; Type = 'File'; Size = $size }
        }
        return [pscustomobject]@{ RemotePath = $Remote; Type = 'Missing'; Size = $null }
    })
}
