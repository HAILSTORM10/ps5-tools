# Pester tests for the shared settings file, known-host ordering, discovery
# fallback and Resolve-PS5Console. No console needed; the settings path is
# redirected to TestDrive and discovery/probing are mocked.
# Run: Invoke-Pester -Path tests\PS5Config.Tests.ps1

#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.0.0' }

Describe 'Shared config' {
    BeforeAll {
        Import-Module (Join-Path $PSScriptRoot '..\PS5Tools\PS5Tools.psd1') -Force
        $script:OldHost = $env:PS5_HOST
        $script:OldFallback = $env:PS5_HOST_FALLBACK
        $global:PS5TestConfig = Join-Path $TestDrive 'cfg\config.json'
        Mock -ModuleName PS5Tools Get-PS5ConfigPath { $global:PS5TestConfig }
    }
    BeforeEach {
        $env:PS5_HOST = $null
        $env:PS5_HOST_FALLBACK = $null
        Remove-Item -LiteralPath (Split-Path $global:PS5TestConfig) -Recurse -Force -ErrorAction SilentlyContinue
    }
    AfterAll {
        $env:PS5_HOST = $script:OldHost
        $env:PS5_HOST_FALLBACK = $script:OldFallback
        Remove-Variable -Scope Global -Name PS5TestConfig -ErrorAction SilentlyContinue
    }

    It 'a missing file reads as no hosts' {
        InModuleScope PS5Tools { @((Read-PS5Config).Hosts).Count | Should -Be 0 }
    }
    It 'writes and reads back, keeping a single host an array in the JSON' {
        InModuleScope PS5Tools {
            Write-PS5Config -Hosts @('10.0.0.5')
            (Read-PS5Config).Hosts | Should -Be @('10.0.0.5')
            Get-Content -Raw (Get-PS5ConfigPath) | Should -Match '\[\s*"10\.0\.0\.5"\s*\]'
        }
    }
    It 'invalid JSON throws and names the path' {
        InModuleScope PS5Tools {
            $null = New-Item -ItemType Directory -Path (Split-Path (Get-PS5ConfigPath)) -Force
            Set-Content -LiteralPath (Get-PS5ConfigPath) -Value '{ nope'
            { Read-PS5Config } | Should -Throw "*$(Get-PS5ConfigPath)*"
        }
    }
    It 'Set-PS5Config trims, drops blanks and dedupes keeping order' {
        Set-PS5Config -Hosts ' b ', 'a', '', 'b', '  '
        (Get-PS5Config).Hosts | Should -Be @('b', 'a')
    }
    It 'Set-PS5Config with an empty list clears' {
        Set-PS5Config -Hosts 'a'
        Set-PS5Config -Hosts @()
        @((Get-PS5Config).Hosts).Count | Should -Be 0
    }
    It 'Set-PS5Config -WhatIf writes nothing' {
        Set-PS5Config -Hosts 'a' -WhatIf
        Test-Path $global:PS5TestConfig | Should -BeFalse
    }
    It 'Get-PS5Config lists environment hosts' {
        $env:PS5_HOST = '10.0.0.1'
        (Get-PS5Config).EnvironmentHosts | Should -Be @('10.0.0.1')
        (Get-PS5Config).Path | Should -Be $global:PS5TestConfig
    }

    Context 'Get-PS5KnownHosts' {
        It 'orders env then config and dedupes' {
            $env:PS5_HOST = '10.0.0.1'
            $env:PS5_HOST_FALLBACK = 'my-ps5.example.ts.net'
            Set-PS5Config -Hosts 'my-ps5.example.ts.net', '10.0.0.7'
            InModuleScope PS5Tools {
                Get-PS5KnownHosts | Should -Be @('10.0.0.1', 'my-ps5.example.ts.net', '10.0.0.7')
            }
        }
        It 'never throws on a broken config file' {
            InModuleScope PS5Tools {
                $null = New-Item -ItemType Directory -Path (Split-Path (Get-PS5ConfigPath)) -Force
                Set-Content -LiteralPath (Get-PS5ConfigPath) -Value '{ nope'
                { Get-PS5KnownHosts } | Should -Not -Throw
            }
        }
    }

    Context 'Get-PS5HostCandidates discovery' {
        It 'scans when nothing is known and strips the port' {
            Mock -ModuleName PS5Tools Find-PS5Console { '10.0.0.9:2121' }
            InModuleScope PS5Tools {
                Get-PS5HostCandidates | Should -Be @('10.0.0.9')
            }
        }
        It 'does not scan when a host is known' {
            Set-PS5Config -Hosts '10.0.0.2'
            Mock -ModuleName PS5Tools Find-PS5Console { throw 'must not scan' }
            InModuleScope PS5Tools {
                Get-PS5HostCandidates | Should -Be @('10.0.0.2')
            }
        }
        It 'throws a clear message when discovery finds nothing' {
            Mock -ModuleName PS5Tools Find-PS5Console { }
            InModuleScope PS5Tools {
                { Get-PS5HostCandidates } | Should -Throw '*none was found*'
            }
        }
    }

    Context 'Save-PS5FoundHosts' {
        It 'puts found hosts first, keeps the old ones after, no duplicates' {
            Set-PS5Config -Hosts 'old', '10.0.0.9'
            InModuleScope PS5Tools {
                $null = Save-PS5FoundHosts -Found @('10.0.0.9', 'new')
                (Read-PS5Config).Hosts | Should -Be @('10.0.0.9', 'new', 'old')
            }
        }
    }

    Context 'Resolve-PS5Console' {
        It 'returns the first candidate that answers' {
            Mock -ModuleName PS5Tools Get-PS5HostCandidates { @('dead', 'alive', 'other') }
            Mock -ModuleName PS5Tools Test-PS5Port { $ComputerName -eq 'alive' }
            Mock -ModuleName PS5Tools Find-PS5Console { throw 'must not scan' }
            Resolve-PS5Console | Should -Be 'alive'
        }
        It 'scans once when no candidate answers and returns the host only' {
            Mock -ModuleName PS5Tools Get-PS5HostCandidates { @('dead') }
            Mock -ModuleName PS5Tools Test-PS5Port { $false }
            Mock -ModuleName PS5Tools Find-PS5Console { '10.0.0.9:2121' }
            Resolve-PS5Console | Should -Be '10.0.0.9'
            Should -Invoke -ModuleName PS5Tools Find-PS5Console -Times 1 -Exactly
        }
        It 'warns and returns nothing when the scan finds nothing' {
            Mock -ModuleName PS5Tools Get-PS5HostCandidates { @('dead') }
            Mock -ModuleName PS5Tools Test-PS5Port { $false }
            Mock -ModuleName PS5Tools Find-PS5Console { }
            $result = Resolve-PS5Console -WarningVariable w -WarningAction SilentlyContinue
            $result | Should -BeNullOrEmpty
            "$w" | Should -BeLike '*dead*'
        }
    }
}
