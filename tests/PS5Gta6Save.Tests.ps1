# Pester tests for the GTA VI save install commands. Offline, synthetic data only:
# never put real save files here.
# Run: Invoke-Pester -Path tests\PS5Gta6Save.Tests.ps1

#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.0.0' }

BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..\PS5Tools\PS5Tools.psd1') -Force

    # A synthetic console ASAV v1 file with a valid header checksum and tag.
    function New-FakeAsav {
        param([string]$Title, [int]$Seed = 1, [int]$CipherLength = 4096)
        InModuleScope PS5Tools -Parameters @{ Title = $Title; Seed = $Seed; CipherLength = $CipherLength } {
            param($Title, $Seed, $CipherLength)
            $stored = 0x170 + $CipherLength + 32
            $b = New-Object byte[] ($stored + 10)   # trailing junk past `stored` is ignored
            $rng = New-Object System.Random $Seed
            $cipher = New-Object byte[] $CipherLength
            $rng.NextBytes($cipher)
            [System.Array]::Copy([System.Text.Encoding]::ASCII.GetBytes('ASAV'), 0, $b, 0, 4)
            Set-PS5Gta6U32 $b 0x04 1
            Set-PS5Gta6U32 $b 0x10 0x180
            Set-PS5Gta6U32 $b 0x14 0x170
            Set-PS5Gta6U32 $b 0x18 380154
            Set-PS5Gta6U32 $b 0x1C 1278672
            [System.Array]::Copy([System.BitConverter]::GetBytes([uint64]1796395918), 0, $b, 0x20, 8)
            $t = [System.Text.Encoding]::Unicode.GetBytes($Title)
            [System.Array]::Copy($t, 0, $b, 0x28, $t.Length)
            Set-PS5Gta6U32 $b 0x168 $stored
            [System.Array]::Copy($cipher, 0, $b, 0x170, $CipherLength)
            Set-PS5Gta6U32 $b 0x160 (Get-PS5Gta6AsavChecksum -Bytes $b)
            $bodyLength = $stored - 32
            [System.Array]::Copy((Get-PS5Gta6SaveTag -Bytes $b -Count $bodyLength), 0, $b, $bodyLength, 32)
            , $b
        }
    }

    function New-FakeExport {
        param([string]$Root, [string]$Title = 'Behind on Payments')
        $slot = Join-Path $Root 'sdimg_SAVEDATASARC0000'
        $null = New-Item -ItemType Directory -Path $slot -Force
        [System.IO.File]::WriteAllBytes((Join-Path $slot 'SARC0000'), (New-FakeAsav -Title $Title -Seed 1))
        $mem = Join-Path $Root 'sdimg_sce_sdmemory'
        $null = New-Item -ItemType Directory -Path $mem -Force
        [System.IO.File]::WriteAllBytes((Join-Path $mem 'memory.dat'), (New-FakeAsav -Title "(Autosave) $Title" -Seed 2))
    }
}

Describe 'GTA VI hashes' {
    It 'checksums a header the game wrote itself' {
        InModuleScope PS5Tools {
            $b = New-Object byte[] 0x128
            Set-PS5Gta6U32 $b 0 6
            Set-PS5Gta6U32 $b 4 380192
            Set-PS5Gta6U32 $b 8 ([Convert]::ToUInt32('dca3f469', 16))
            [System.Array]::Copy([System.BitConverter]::GetBytes([uint64]1796395918), 0, $b, 0x10, 8)
            [System.Array]::Copy([byte[]]@(0x00, 0x89, 0xa4, 0x30), 0, $b, 0x18, 4)
            Set-PS5Gta6U32 $b 0x1C 380154
            Set-PS5Gta6U32 $b 0x20 1278672
            $t = [System.Text.Encoding]::Unicode.GetBytes('(Autosave) Behind on Payments')
            [System.Array]::Copy($t, 0, $b, 0x24, $t.Length)
            Get-PS5Gta6SlotHeaderChecksum -Header $b | Should -Be ([Convert]::ToUInt32('64503f03', 16))
        }
    }

    It 'resumes SHA-256 like HMAC-SHA256 for <len> bytes' -ForEach @(
        @{ len = 0 }, @{ len = 1 }, @{ len = 55 }, @{ len = 56 }, @{ len = 63 }, @{ len = 64 }, @{ len = 65 }, @{ len = 1000 }
    ) {
        InModuleScope PS5Tools -Parameters @{ len = $len } {
            param($len)
            $key = New-Object byte[] 64
            (New-Object System.Random 7).NextBytes($key)
            $ipad = [byte[]]($key | ForEach-Object { $_ -bxor 0x36 })
            $opad = [byte[]]($key | ForEach-Object { $_ -bxor 0x5c })
            $iv = [PS5Tools.Gta6Hash]::Iv
            $inner = [PS5Tools.Gta6Hash]::Sha256Compress($iv, $ipad, 0)
            $outer = [PS5Tools.Gta6Hash]::Sha256Compress($iv, $opad, 0)
            $data = New-Object byte[] $len
            (New-Object System.Random 9).NextBytes($data)
            $first = [PS5Tools.Gta6Hash]::Sha256Resume($inner, $data, 0, $len)
            $got = [PS5Tools.Gta6Hash]::Sha256Resume($outer, $first, 0, 32)
            $want = (New-Object System.Security.Cryptography.HMACSHA256 (, $key)).ComputeHash($data)
            [System.BitConverter]::ToString($got) | Should -Be ([System.BitConverter]::ToString($want))
        }
    }

    It 'names containers with FNV-1a 64' {
        InModuleScope PS5Tools {
            Get-PS5Gta6ContainerName -Name 'SARC0000' | Should -Be 'SARC0000~f3a9b4e1a0576c96'
            Get-PS5Gta6ContainerName -Name 'Player' | Should -Be 'Player~333dc56ddffd8ea0'
            Get-PS5Gta6ContainerName -Name 'SettingsProfileSettings' | Should -Be 'SettingsProfileSettings~0b4e25fca06268d0'
        }
    }
}

Describe 'ASAV conversion' {
    It 'validates, converts to v2 keeping the ciphertext, and rejects a tampered file' {
        $raw = New-FakeAsav -Title 'Behind on Payments'
        InModuleScope PS5Tools -Parameters @{ raw = $raw } {
            param($raw)
            Test-PS5Gta6AsavFile -Bytes $raw | Should -BeTrue
            $v2 = ConvertTo-PS5Gta6V2Save -Bytes $raw
            (Get-PS5Gta6AsavHeader -Bytes $v2).Version | Should -Be 2
            $v2.Length | Should -Be (0x170 + 4096 + 32)
            Test-PS5Gta6AsavFile -Bytes $v2 | Should -BeTrue
            [System.Convert]::ToBase64String($v2, 0x170, 4096) | Should -Be ([System.Convert]::ToBase64String($raw, 0x170, 4096))
            $bad = [byte[]]$raw.Clone()
            $bad[0x200] = $bad[0x200] -bxor 1
            Test-PS5Gta6AsavFile -Bytes $bad | Should -BeFalse
        }
    }
}

Describe 'Slot header' {
    It 'validates, and fails on a changed title or a different save' {
        $a = New-FakeAsav -Title 'Behind on Payments' -Seed 1
        $b = New-FakeAsav -Title 'Behind on Payments' -Seed 5
        InModuleScope PS5Tools -Parameters @{ a = $a; b = $b } {
            param($a, $b)
            $save = ConvertTo-PS5Gta6V2Save -Bytes $a
            $other = ConvertTo-PS5Gta6V2Save -Bytes $b
            $hdr = New-PS5Gta6SlotHeader -Save $save -Colour ([byte[]]@(1, 2, 3, 4))
            $hdr.Length | Should -Be 296
            Test-PS5Gta6SlotHeader -Header $hdr -Save $save | Should -BeTrue
            $tampered = [byte[]]$hdr.Clone()
            $tampered[0x24] = $tampered[0x24] -bxor 1
            Test-PS5Gta6SlotHeader -Header $tampered -Save $save | Should -BeFalse
            Test-PS5Gta6SlotHeader -Header $hdr -Save $other | Should -BeFalse
        }
    }
}

Describe 'Install-PS5Gta6Save' {
    BeforeEach {
        $script:export = Join-Path $TestDrive ('export' + [guid]::NewGuid().ToString('N'))
        $script:saves = Join-Path $TestDrive ('saves' + [guid]::NewGuid().ToString('N'))
        New-FakeExport -Root $script:export
    }

    It 'installs SARC0000 and SARC0015 with manifests and leaves other containers alone' {
        $player = Join-Path $script:saves 'Player~333dc56ddffd8ea0\v3'
        $null = New-Item -ItemType Directory -Path $player -Force
        [System.IO.File]::WriteAllBytes((Join-Path $player '0'), [byte[]](1, 2, 3))
        $rows = @(Install-PS5Gta6Save -Path $script:export -Destination $script:saves)
        $rows.Count | Should -Be 2
        ($rows | ForEach-Object Status | Sort-Object -Unique) | Should -Be 'New'
        $folder = Get-ChildItem -LiteralPath $script:saves -Directory | Where-Object Name -like 'SARC0015~*'
        $folder | Should -Not -BeNullOrEmpty
        $manifest = [System.IO.File]::ReadAllBytes((Join-Path $folder.FullName 'v1\manifest'))
        $expected = [byte[]]@(8, 0, 0, 0) + [System.Text.Encoding]::ASCII.GetBytes('SARC0015') +
            [byte[]]@(8, 0, 0, 0) + [System.Text.Encoding]::ASCII.GetBytes('SARC0015') +
            [byte[]]@(14, 0, 0, 0) + [System.Text.Encoding]::ASCII.GetBytes('Save Game Data') +
            [byte[]]@(16, 0, 0, 0) + [System.Text.Encoding]::ASCII.GetBytes('Save Game Header')
        [System.BitConverter]::ToString($manifest) | Should -Be ([System.BitConverter]::ToString($expected))
        Test-Path -LiteralPath (Join-Path $script:saves 'SARC0000~f3a9b4e1a0576c96\v1\0') | Should -BeTrue
        [System.IO.File]::ReadAllBytes((Join-Path $player '0')).Length | Should -Be 3
    }

    It 'carries the colour over from an existing header with the same mission title' {
        $first = @(Install-PS5Gta6Save -Path $script:export -Destination $script:saves)
        $hdrPath = Join-Path $script:saves 'SARC0000~f3a9b4e1a0576c96\v1\1'
        $h = [System.IO.File]::ReadAllBytes($hdrPath)
        $h[0x18] = 9; $h[0x19] = 8; $h[0x1A] = 7; $h[0x1B] = 6
        [System.IO.File]::WriteAllBytes($hdrPath, $h)
        $null = Install-PS5Gta6Save -Path $script:export -Destination $script:saves
        $new = [System.IO.File]::ReadAllBytes($hdrPath)
        $new[0x18..0x1B] | Should -Be @(9, 8, 7, 6)
        # the autosave shares the mission title, so it takes the same colour
        $auto = Get-ChildItem -LiteralPath $script:saves -Directory | Where-Object Name -like 'SARC0015~*'
        $a = [System.IO.File]::ReadAllBytes((Join-Path $auto.FullName 'v1\1'))
        $a[0x18..0x1B] | Should -Be @(9, 8, 7, 6)
    }

    It 'writes nothing with -WhatIf' {
        $rows = @(Install-PS5Gta6Save -Path $script:export -Destination $script:saves -WhatIf)
        $rows.Count | Should -Be 2
        Test-Path -LiteralPath $script:saves | Should -BeFalse
    }

    It 'reports Unchanged on a second run and backs up the existing containers' {
        $null = Install-PS5Gta6Save -Path $script:export -Destination $script:saves
        $rows = @(Install-PS5Gta6Save -Path $script:export -Destination $script:saves)
        ($rows | ForEach-Object Status | Sort-Object -Unique) | Should -Be 'Unchanged'
        @(Get-ChildItem -LiteralPath $script:export -Filter 'PC saves before import *.zip').Count | Should -BeGreaterThan 0
    }

    It 'throws on a corrupt input and writes nothing' {
        $file = Join-Path $script:export 'sdimg_sce_sdmemory\memory.dat'
        $b = [System.IO.File]::ReadAllBytes($file)
        $b[0x300] = $b[0x300] -bxor 1
        [System.IO.File]::WriteAllBytes($file, $b)
        { Install-PS5Gta6Save -Path $script:export -Destination $script:saves } | Should -Throw '*SARC0015*fails its own checks*'
        Test-Path -LiteralPath $script:saves | Should -BeFalse
    }
}

Describe 'Test-PS5Gta6Save' {
    It 'lists installed slots and flags a broken header checksum' {
        $export = Join-Path $TestDrive ('export' + [guid]::NewGuid().ToString('N'))
        $saves = Join-Path $TestDrive ('saves' + [guid]::NewGuid().ToString('N'))
        New-FakeExport -Root $export
        $null = Install-PS5Gta6Save -Path $export -Destination $saves
        @(Test-PS5Gta6Save -Path $saves | Where-Object { -not $_.Listed }).Count | Should -Be 0
        @(Test-PS5Gta6Save -Path $saves).Count | Should -Be 2
        $hdrPath = Join-Path $saves 'SARC0000~f3a9b4e1a0576c96\v1\1'
        $h = [System.IO.File]::ReadAllBytes($hdrPath)
        $h[0x0C] = $h[0x0C] -bxor 1
        [System.IO.File]::WriteAllBytes($hdrPath, $h)
        $rows = @(Test-PS5Gta6Save -Path $saves)
        ($rows | Where-Object Container -like 'SARC0000~*').Listed | Should -BeFalse
        ($rows | Where-Object Container -like 'SARC0015~*').Listed | Should -BeTrue
    }
}

Describe 'ASAV v1 conversion' {
    It 'round-trips v2 -> v1 -> v2 and v1 -> v2 -> v1 byte-identically' {
        $raw = New-FakeAsav -Title 'Behind on Payments'
        InModuleScope PS5Tools -Parameters @{ raw = $raw } {
            param($raw)
            $v1 = [byte[]]$raw[0..(0x170 + 4096 + 32 - 1)]   # the fake's junk tail is not part of the save
            $v2 = ConvertTo-PS5Gta6V2Save -Bytes $v1
            $back = ConvertTo-PS5Gta6V1Save -Bytes $v2
            (Get-PS5Gta6AsavHeader -Bytes $back).Version | Should -Be 1
            Test-PS5Gta6AsavFile -Bytes $back | Should -BeTrue
            [System.Convert]::ToBase64String($back) | Should -Be ([System.Convert]::ToBase64String($v1))
            [System.Convert]::ToBase64String((ConvertTo-PS5Gta6V2Save -Bytes $back)) | Should -Be ([System.Convert]::ToBase64String($v2))
        }
    }
}

Describe 'GTA VI console mapping' {
    It 'maps slots to console images and files, and refuses everything else' {
        InModuleScope PS5Tools {
            $a = Get-PS5Gta6ConsoleTarget -Name 'SARC0015'
            $a.Save | Should -Be 'sdimg_sce_sdmemory'; $a.File | Should -Be 'memory.dat'; $a.FixedSize | Should -BeTrue
            $b = Get-PS5Gta6ConsoleTarget -Name 'SARC0003'
            $b.Save | Should -Be 'sdimg_SAVEDATASARC0003'; $b.File | Should -Be 'SARC0003'; $b.FixedSize | Should -BeFalse
            Get-PS5Gta6ConsoleTarget -Name 'SARC0014' | Should -Not -BeNullOrEmpty
            Get-PS5Gta6ConsoleTarget -Name 'SARC0016' | Should -BeNullOrEmpty
            Get-PS5Gta6ConsoleTarget -Name 'Player' | Should -BeNullOrEmpty
            Get-PS5Gta6ConsoleTarget -Name 'SettingsProfileSettings' | Should -BeNullOrEmpty
        }
    }

    It 'zero-pads to the fixed size and refuses a save that is too large' {
        InModuleScope PS5Tools {
            $save = [byte[]](1..10)
            $buf = Get-PS5Gta6ConsoleBuffer -Save $save -FixedSize 16
            $buf.Length | Should -Be 16
            ($buf[0..9] -join ',') | Should -Be ($save -join ',')
            ($buf[10..15] | Measure-Object -Sum).Sum | Should -Be 0
            { Get-PS5Gta6ConsoleBuffer -Save $save -FixedSize 8 } | Should -Throw '*refusing to write*'
            (Get-PS5Gta6ConsoleBuffer -Save $save).Length | Should -Be 10
        }
    }
}

Describe 'Send-PS5Gta6Save' {
    BeforeEach {
        $script:pc = Join-Path $TestDrive ('pc' + [guid]::NewGuid().ToString('N'))
        $script:backup = Join-Path $TestDrive ('bk' + [guid]::NewGuid().ToString('N'))
        $names = @{}
        foreach ($n in 'SARC0003', 'SARC0015', 'Player', 'SettingsProfileSettings') {
            $names[$n] = InModuleScope PS5Tools -Parameters @{ n = $n } { param($n) Get-PS5Gta6ContainerName -Name $n }
        }
        $script:v1 = @{}
        $seed = 10
        foreach ($n in 'SARC0003', 'SARC0015', 'Player', 'SettingsProfileSettings') {
            $seed++
            $v1 = New-FakeAsav -Title "Mission $n" -Seed $seed
            $v1 = $v1[0..(0x170 + 4096 + 32 - 1)]
            $v2 = InModuleScope PS5Tools -Parameters @{ b = [byte[]]$v1 } { param($b) ConvertTo-PS5Gta6V2Save -Bytes $b }
            $script:v1[$n] = [byte[]]$v1
            $dir = Join-Path $script:pc "$($names[$n])\v2"
            $null = New-Item -ItemType Directory -Path $dir -Force
            [System.IO.File]::WriteAllBytes((Join-Path $dir '0'), $v2)
        }
        # console state: image -> file -> bytes
        $global:Gta6Con = @{
            Uploads = @(); Unmounts = 0; Mounts = 0; Mounted = $null; FailUpload = $false
            Files = @{
                'sdimg_SAVEDATASARC0003' = @{ 'SARC0003' = [byte[]](1, 2, 3) }
                'sdimg_sce_sdmemory'     = @{ 'memory.dat' = (New-Object byte[] 2097152) }
            }
        }
        $records = @(
            [pscustomobject]@{ Index = 4; TitleId = 'PPSA38500'; SaveName = 'sdimg_SAVEDATASARC0003'; UserId = 'u1'; IsBackup = $false }
            [pscustomobject]@{ Index = 9; TitleId = 'PPSA38500'; SaveName = 'sdimg_sce_sdmemory'; UserId = 'u1'; IsBackup = $false }
        )
        $global:Gta6Records = $records
        Mock Resolve-PS5Host -ModuleName PS5Tools { '10.0.0.5' }
        Mock Get-PS5Save -ModuleName PS5Tools { $global:Gta6Records }
        Mock Receive-PS5Item -ModuleName PS5Tools { [System.IO.File]::WriteAllBytes($Local, [byte[]](9, 9, 9)) }
        Mock Mount-PS5SaveRecord -ModuleName PS5Tools {
            $rec = $global:Gta6Records | Where-Object Index -eq $Index
            $global:Gta6Con.Mounts++
            $global:Gta6Con.Mounted = $rec.SaveName
            [pscustomobject]@{ Files = @($global:Gta6Con.Files[$rec.SaveName].GetEnumerator() | ForEach-Object {
                [pscustomobject]@{ Name = $_.Key; IsDirectory = $false; Size = [int64]$_.Value.Length } }) }
        }
        Mock Receive-PS5SaveFile -ModuleName PS5Tools {
            [System.IO.File]::WriteAllBytes($Destination, [byte[]]$global:Gta6Con.Files[$global:Gta6Con.Mounted][$Name])
            [int64]1
        }
        Mock Send-PS5SaveFile -ModuleName PS5Tools {
            $global:Gta6Con.Uploads += $Name
            if ($global:Gta6Con.FailUpload) { throw 'upload failed' }
            $global:Gta6Con.Files[$global:Gta6Con.Mounted][$Name] = [System.IO.File]::ReadAllBytes($Path)
        }
        Mock Dismount-PS5SaveRecord -ModuleName PS5Tools { $global:Gta6Con.Unmounts++ }
    }
    AfterAll { Remove-Variable -Name Gta6Con, Gta6Records -Scope Global -ErrorAction SilentlyContinue }

    It 'writes SARC0003 and the padded autosave, never Player or settings' {
        $rows = @(Send-PS5Gta6Save -Path $script:pc -BackupPath $script:backup -Confirm:$false)
        $rows.Count | Should -Be 2
        ($rows | ForEach-Object Status | Sort-Object -Unique) | Should -Be 'Written'
        ($rows | Where-Object Name -eq 'SARC0015').ConsoleSave | Should -Be 'sdimg_sce_sdmemory'
        ($rows | Where-Object Name -eq 'SARC0015').ConsoleFile | Should -Be 'memory.dat'
        ($rows | Where-Object Name -eq 'SARC0003').ConsoleFile | Should -Be 'SARC0003'
        $global:Gta6Con.Uploads.Count | Should -Be 2
        $global:Gta6Con.Uploads | Should -Contain 'SARC0003'
        $global:Gta6Con.Uploads | Should -Contain 'memory.dat'
        $sarc = [byte[]]$global:Gta6Con.Files['sdimg_SAVEDATASARC0003']['SARC0003']
        [System.Convert]::ToBase64String($sarc) | Should -Be ([System.Convert]::ToBase64String($script:v1['SARC0003']))
        $mem = [byte[]]$global:Gta6Con.Files['sdimg_sce_sdmemory']['memory.dat']
        $mem.Length | Should -Be 2097152
        [System.Convert]::ToBase64String($mem, 0, $script:v1['SARC0015'].Length) | Should -Be ([System.Convert]::ToBase64String($script:v1['SARC0015']))
        $global:Gta6Con.Unmounts | Should -Be 4   # write mount + the re-mount that checks the copy-back
        Test-Path -LiteralPath (Join-Path $script:backup 'sdimg_SAVEDATASARC0003') | Should -BeTrue
        Should -Invoke Receive-PS5Item -ModuleName PS5Tools -Times 2 -ParameterFilter {
            $Remote -like '/user/home/u1/savedata_prospero/PPSA38500/sdimg_*' }
    }

    It 'honours -Slot' {
        $rows = @(Send-PS5Gta6Save -Path $script:pc -Slot SARC0015 -BackupPath $script:backup -Confirm:$false)
        $rows.Count | Should -Be 1
        $rows[0].Name | Should -Be 'SARC0015'
    }

    It 'makes no mount, upload or backup call under -WhatIf' {
        $rows = @(Send-PS5Gta6Save -Path $script:pc -BackupPath $script:backup -WhatIf)
        ($rows | ForEach-Object Status | Sort-Object -Unique) | Should -Be 'WouldWrite'
        Should -Invoke Mount-PS5SaveRecord -ModuleName PS5Tools -Times 0
        Should -Invoke Send-PS5SaveFile -ModuleName PS5Tools -Times 0
        Should -Invoke Receive-PS5Item -ModuleName PS5Tools -Times 0
        Should -Invoke Dismount-PS5SaveRecord -ModuleName PS5Tools -Times 0
    }

    It 'reports Unchanged and uploads nothing when the console already matches' {
        $global:Gta6Con.Files['sdimg_SAVEDATASARC0003']['SARC0003'] = $script:v1['SARC0003']
        $mem = New-Object byte[] 2097152
        [System.Array]::Copy($script:v1['SARC0015'], 0, $mem, 0, $script:v1['SARC0015'].Length)
        $global:Gta6Con.Files['sdimg_sce_sdmemory']['memory.dat'] = $mem
        $rows = @(Send-PS5Gta6Save -Path $script:pc -BackupPath $script:backup -Confirm:$false)
        ($rows | ForEach-Object Status | Sort-Object -Unique) | Should -Be 'Unchanged'
        Should -Invoke Send-PS5SaveFile -ModuleName PS5Tools -Times 0
        $global:Gta6Con.Unmounts | Should -Be 2
    }

    It 'unmounts even when the upload throws' {
        $global:Gta6Con.FailUpload = $true
        { Send-PS5Gta6Save -Path $script:pc -Slot SARC0003 -BackupPath $script:backup -Confirm:$false } | Should -Throw '*upload failed*'
        $global:Gta6Con.Mounts | Should -Be 1
        $global:Gta6Con.Unmounts | Should -Be 1
    }

    It 'reports NoConsoleSlot when the console has no such image' {
        $global:Gta6Records = @($global:Gta6Records | Where-Object SaveName -ne 'sdimg_SAVEDATASARC0003')
        $rows = @(Send-PS5Gta6Save -Path $script:pc -BackupPath $script:backup -Confirm:$false)
        ($rows | Where-Object Name -eq 'SARC0003').Status | Should -Be 'NoConsoleSlot'
        ($rows | Where-Object Name -eq 'SARC0015').Status | Should -Be 'Written'
    }

    It 'reports Invalid for a tampered PC save and sends nothing for it' {
        $f = Get-ChildItem -LiteralPath $script:pc -Directory | Where-Object Name -like 'SARC0003~*'
        $p = Join-Path $f.FullName 'v2\0'
        $b = [System.IO.File]::ReadAllBytes($p); $b[0x200] = $b[0x200] -bxor 1
        [System.IO.File]::WriteAllBytes($p, $b)
        $rows = @(Send-PS5Gta6Save -Path $script:pc -BackupPath $script:backup -Confirm:$false)
        ($rows | Where-Object Name -eq 'SARC0003').Status | Should -Be 'Invalid'
        $global:Gta6Con.Uploads | Should -Be @('memory.dat')
    }
}
