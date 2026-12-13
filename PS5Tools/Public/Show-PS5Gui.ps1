function Show-PS5Gui {
<#
.SYNOPSIS
Opens the PS5 Tools desktop window (Windows only).

.DESCRIPTION
A simple window for browsing and transferring files, sending payloads, reading
logs, managing saves and power, and setting the console address. It finds the
console by itself; addresses are kept in the shared settings file (see
Get-PS5Config). Needs an STA thread: double-click PS5Tools.cmd, or run
powershell -STA -Command "Import-Module .\PS5Tools; Show-PS5Gui".

.EXAMPLE
Show-PS5Gui
#>
    [CmdletBinding()]
    param()

    if ($env:OS -ne 'Windows_NT') { throw 'The PS5 Tools window only runs on Windows.' }
    if ([System.Threading.Thread]::CurrentThread.GetApartmentState() -ne 'STA') {
        throw 'The window needs an STA thread. Run: powershell -STA -Command "Import-Module PS5Tools; Show-PS5Gui"'
    }

    try {
        Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Windows.Forms, Microsoft.VisualBasic
        $window = New-PS5GuiWindow
        Initialize-PS5GuiHandlers
        [void]$window.ShowDialog()
    }
    catch {
        [System.Windows.MessageBox]::Show("PS5 Tools could not start:`n`n$($_.Exception.Message)", 'PS5 Tools', 'OK', 'Error') | Out-Null
    }
    finally {
        Close-PS5Gui
    }
}
