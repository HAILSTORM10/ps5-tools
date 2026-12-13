# Pester tests for the desktop UI's pure helpers and its XAML. No console and no
# window is shown. Run: Invoke-Pester -Path tests\PS5Gui.Tests.ps1

#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.0.0' }

Describe 'ConvertFrom-PS5FtpListing' {
    BeforeAll { Import-Module (Join-Path $PSScriptRoot '..\PS5Tools\PS5Tools.psd1') -Force }

    It 'parses directories, files with spaces, and skips noise' {
        InModuleScope PS5Tools {
            $listing = @(
                'total 3',
                'drwxr-xr-x 2 0 0 4096 Oct 18 14:02 .',
                'drwxr-xr-x 2 0 0 4096 Oct 18 14:02 ..',
                'drwxrwxrwx 2 0 0 65536 Oct 18 14:02 pldmgr',
                '-rw-r--r-- 1 0 0 1234 Oct 18 14:02 my game.iso',
                'lrwxrwxrwx 1 0 0 5 Oct 18 14:02 link',
                'short line'
            ) -join "`r`n"
            $items = @(ConvertFrom-PS5FtpListing -Listing $listing)
            $items.Count | Should -Be 2
            $items[0].Name | Should -Be 'pldmgr'
            $items[0].IsDirectory | Should -BeTrue
            $items[1].Name | Should -Be 'my game.iso'
            $items[1].IsDirectory | Should -BeFalse
            $items[1].Size | Should -Be 1234
            $items[1].Size | Should -BeOfType [long]
        }
    }
    It 'an empty listing gives nothing' {
        InModuleScope PS5Tools { @(ConvertFrom-PS5FtpListing -Listing '').Count | Should -Be 0 }
    }
}

Describe 'GUI helpers' {
    BeforeAll { Import-Module (Join-Path $PSScriptRoot '..\PS5Tools\PS5Tools.psd1') -Force }

    It 'Format-PS5CommandLine quotes strings, joins arrays, leaves ints bare' {
        InModuleScope PS5Tools {
            Format-PS5CommandLine -Command 'Send-PS5Item' -Parameters @{ Remote = '/data/x.iso'; Local = 'C:\a b\x.iso' } |
                Should -Be "Send-PS5Item -Local 'C:\a b\x.iso' -Remote '/data/x.iso'"
            Format-PS5CommandLine -Command 'Get-PS5Log' -Parameters @{ Tail = 200; Pattern = "it's" } |
                Should -Be "Get-PS5Log -Pattern 'it''s' -Tail 200"
            Format-PS5CommandLine -Command 'Set-PS5Autoload' -Parameters @{ AutoloadList = @('a', 'b') } |
                Should -Be "Set-PS5Autoload -AutoloadList 'a','b'"
        }
    }
    It 'Format-PS5CommandLine writes switches' {
        InModuleScope PS5Tools {
            Format-PS5CommandLine -Command 'X' -Parameters @{ Live = $true; Confirm = $false } |
                Should -Be 'X -Confirm:$false -Live'
        }
    }
    It 'joins and splits remote paths' {
        InModuleScope PS5Tools {
            Join-PS5RemotePath '/' 'a' | Should -Be '/a'
            Join-PS5RemotePath '/data/' 'a' | Should -Be '/data/a'
            Get-PS5RemoteParent '/data/pldmgr' | Should -Be '/data'
            Get-PS5RemoteParent '/data' | Should -Be '/'
            Get-PS5RemoteParent '/' | Should -Be '/'
        }
    }
}

Describe 'MainWindow.xaml' {
    BeforeAll {
        $root = Join-Path $PSScriptRoot '..\PS5Tools'
        $script:XamlText = Get-Content -Raw -LiteralPath (Join-Path $root 'Gui\MainWindow.xaml')
        $script:CodeText = (Get-Content -Raw -LiteralPath (Join-Path $root 'Private\Gui.ps1')) +
            (Get-Content -Raw -LiteralPath (Join-Path $root 'Public\Show-PS5Gui.ps1'))
        $script:Names = @([regex]::Matches($script:XamlText, 'x:Name="([^"]+)"') | ForEach-Object { $_.Groups[1].Value })
    }

    It 'is well-formed XML' {
        { [xml]$script:XamlText } | Should -Not -Throw
    }
    It 'has unique x:Name values' {
        @($script:Names | Group-Object | Where-Object Count -gt 1).Count | Should -Be 0
    }
    It 'defines every control the code looks up' {
        # Controls are used as $g.<Name> or $script:PS5Gui.<Name>; these keys are state, not controls.
        $state = 'Window', 'Host', 'Runspace', 'Job', 'Timer', 'Started', 'ListedPath', 'Actions'
        $used = @([regex]::Matches($script:CodeText, '\$(?:g|script:PS5Gui)\.(\w+)') | ForEach-Object { $_.Groups[1].Value } |
            Where-Object { $state -notcontains $_ } | Select-Object -Unique)
        $used.Count | Should -BeGreaterThan 20
        @($used | Where-Object { $script:Names -notcontains $_ }) | Should -Be @()
    }
    It 'builds the window' -Skip:([System.Threading.Thread]::CurrentThread.GetApartmentState() -ne 'STA') {
        Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
        $window = [System.Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader ([xml]$script:XamlText)))
        $window | Should -BeOfType [System.Windows.Window]
    }
}
