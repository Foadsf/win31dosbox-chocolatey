$ErrorActionPreference = 'Stop'

$toolsDir = Split-Path -Parent $MyInvocation.MyCommand.Definition

$win31dosboxUrl = 'https://mendelson.org/Win31DOSBox.zip'
$win31dosboxSha = 'A4561F49A539606826378C1EFA9BA5A8C7698C9C57660B8D4376233DAFD08117'

$windows311IsoUrl = 'https://archive.org/download/windows-3.1_202011/WINDOWS_3.1.ISO'
$windows311IsoSha = '927AB5A3AFBED60E28A48D5A7728D3F9CE447178AA279B57A4FEBC42ACA1009B'

$logFile = Join-Path $toolsDir 'install-log.txt'
Set-Content -LiteralPath $logFile -Value "=== Win31DOSBox Install Log ($(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')) ==="

function Expand-Iso9660LittleEndian {
    param(
        [Parameter(Mandatory = $true)][string]$IsoPath,
        [Parameter(Mandatory = $true)][string]$Destination
    )
    $bytes = [System.IO.File]::ReadAllBytes($IsoPath)
    $pvdOffset = 16 * 2048
    $rootRecOffset = $pvdOffset + 156
    $rootLba = [System.BitConverter]::ToUInt32($bytes, $rootRecOffset + 2)
    $rootLen = [System.BitConverter]::ToUInt32($bytes, $rootRecOffset + 10)

    $extractedCount = 0
    $queue = New-Object 'System.Collections.Generic.Queue[object]'
    $queue.Enqueue(@{ Lba = $rootLba; Length = $rootLen; OutDir = $Destination })

    while ($queue.Count -gt 0) {
        $item = $queue.Dequeue()
        $lba = [uint32]$item.Lba
        $length = [uint32]$item.Length
        $outDir = [string]$item.OutDir

        New-Item -ItemType Directory -Path $outDir -Force | Out-Null
        $baseOff = [int]($lba * 2048)
        $pos = 0
        while ($pos -lt [int]$length) {
            $recLen = $bytes[$baseOff + $pos]
            if ($recLen -eq 0) {
                $pos = (([int][math]::Floor($pos / 2048)) + 1) * 2048
                continue
            }
            $recOff = $baseOff + $pos
            $extLba = [System.BitConverter]::ToUInt32($bytes, $recOff + 2)
            $extLen = [System.BitConverter]::ToUInt32($bytes, $recOff + 10)
            $flags = $bytes[$recOff + 25]
            $nameLen = $bytes[$recOff + 32]
            $pos += $recLen

            if ($nameLen -eq 1 -and ($bytes[$recOff + 33] -eq 0 -or $bytes[$recOff + 33] -eq 1)) {
                continue
            }
            $rawName = [System.Text.Encoding]::ASCII.GetString($bytes, $recOff + 33, $nameLen)
            $cleanName = ($rawName -replace "`0", '').Split(';')[0].TrimEnd('.')
            if ([string]::IsNullOrWhiteSpace($cleanName)) { continue }

            $targetPath = Join-Path $outDir $cleanName
            if (($flags -band 2) -ne 0) {
                $queue.Enqueue(@{ Lba = $extLba; Length = $extLen; OutDir = $targetPath })
            }
            else {
                $fileOff = [int]($extLba * 2048)
                $fileBuf = New-Object byte[] $extLen
                [System.Buffer]::BlockCopy($bytes, $fileOff, $fileBuf, 0, [int]$extLen)
                [System.IO.File]::WriteAllBytes($targetPath, $fileBuf)
                $extractedCount++
            }
        }
    }

    return $extractedCount
}

# 1. Download Win31DOSBox infrastructure
Write-Host '[1/6] Downloading Win31DOSBox infrastructure...'
$win31dosboxZip = Join-Path $toolsDir 'Win31DOSBoxSetup.zip'
Get-ChocolateyWebFile `
    -PackageName 'win31dosbox' `
    -FileFullPath $win31dosboxZip `
    -Url $win31dosboxUrl `
    -Checksum $win31dosboxSha `
    -ChecksumType 'sha256'

# 2. Download Windows 3.1 ISO
Write-Host '[2/6] Downloading Windows 3.1 ISO...'
$windows311Iso = Join-Path $toolsDir 'WINDOWS_3.1.ISO'
Get-ChocolateyWebFile `
    -PackageName 'win31dosbox' `
    -FileFullPath $windows311Iso `
    -Url $windows311IsoUrl `
    -Checksum $windows311IsoSha `
    -ChecksumType 'sha256'

# 3. Extract Win31DOSBox using Chocolatey's built-in unzip
Write-Host '[3/6] Extracting Win31DOSBox...'
$extractPath = Join-Path $toolsDir 'Win31DOSBox-temp'
if (Test-Path -LiteralPath $extractPath) { Remove-Item -LiteralPath $extractPath -Recurse -Force }
Get-ChocolateyUnzip -FileFullPath $win31dosboxZip -Destination $extractPath

$installerMatch = Get-ChildItem -Path $extractPath -Recurse -Filter 'InstallWin31DOSBox.exe' -ErrorAction SilentlyContinue | Select-Object -First 1
if (-not $installerMatch) {
    throw 'Could not locate InstallWin31DOSBox.exe after extraction.'
}

$desiredRoot = Join-Path $toolsDir 'Win31DOSBox'
if (Test-Path -LiteralPath $desiredRoot) { Remove-Item -LiteralPath $desiredRoot -Recurse -Force }
Move-Item -LiteralPath $installerMatch.DirectoryName -Destination $desiredRoot -Force
if (Test-Path -LiteralPath $extractPath) { Remove-Item -LiteralPath $extractPath -Recurse -Force -ErrorAction SilentlyContinue }

# 4. Extract Windows 3.1 ISO into SETUP and patch SETUP.SHH for unattended setup
Write-Host '[4/6] Extracting Windows 3.1 installation media into SETUP...'
$setupDir = Join-Path $desiredRoot 'SETUP'
if (Test-Path -LiteralPath $setupDir) { Remove-Item -LiteralPath $setupDir -Recurse -Force }
New-Item -ItemType Directory -Path $setupDir -Force | Out-Null

$extractedFiles = Expand-Iso9660LittleEndian -IsoPath $windows311Iso -Destination $setupDir
Add-Content -LiteralPath $logFile -Value "Extracted $extractedFiles files from WINDOWS_3.1.ISO into SETUP."

$setupShh = Join-Path $setupDir 'SETUP.SHH'
if (-not (Test-Path -LiteralPath $setupShh) -or -not (Test-Path -LiteralPath (Join-Path $setupDir 'SETUP.INF'))) {
    throw "ISO extraction incomplete: SETUP.SHH or SETUP.INF missing in '$setupDir'."
}

# Prevent InstallWin31DOSBox.exe from injecting "HP LaserJet 4/4M" (absent on Win 3.1 ISO, which triggers a modal disk prompt)
$shhContent = [System.IO.File]::ReadAllText($setupShh, [System.Text.Encoding]::ASCII)
$shhPatched = $shhContent.Replace('"HP LaserJet III",LPT1:', "`"Apple LaserWriter II NTX`",LPT1.DOS:`r`n`"Generic / Text Only`",LPT2.DOS:")
[System.IO.File]::WriteAllText($setupShh, $shhPatched, [System.Text.Encoding]::ASCII)
Add-Content -LiteralPath $logFile -Value 'Patched SETUP.SHH printers for unattended Windows 3.1 installation.'

# 5. Run InstallWin31DOSBox.exe using its native /verysilent switch
Write-Host '[5/6] Running InstallWin31DOSBox.exe /verysilent (~1 minute)...'
$installerExe = Join-Path $desiredRoot 'InstallWin31DOSBox.exe'
$win31Exe = Join-Path $desiredRoot 'Win31DOSBox.exe'

$proc = Start-Process -FilePath $installerExe -ArgumentList '/verysilent' -WorkingDirectory $desiredRoot -PassThru
$finished = $proc.WaitForExit(600000) # 10 minute ceiling
if (-not $finished) {
    try { $proc.Kill() } catch {}
    throw 'InstallWin31DOSBox.exe /verysilent timed out after 10 minutes.'
}

$exitCode = $proc.ExitCode
Add-Content -LiteralPath $logFile -Value "InstallWin31DOSBox.exe exit code: $exitCode"
if ($exitCode -ne 0 -and $exitCode -ne -1) {
    throw "InstallWin31DOSBox.exe failed with exit code $exitCode. See $logFile."
}

$winCom = Join-Path $desiredRoot 'C-DRIVE\WINDOWS\WIN.COM'
if (-not (Test-Path -LiteralPath $win31Exe) -or -not (Test-Path -LiteralPath $winCom)) {
    throw "Windows 3.1 installation verification failed: Win31DOSBox.exe or C-DRIVE\WINDOWS\WIN.COM missing."
}

# 6. Prevent auto-shimming of internal helper executables and create clean 'win31' shim
Write-Host '[6/6] Finalizing shims and cleaning temporary archives...'
Get-ChildItem -Path $desiredRoot -Recurse -Filter '*.exe' | ForEach-Object {
    New-Item -ItemType File -Path "$($_.FullName).ignore" -Force | Out-Null
}

Install-BinFile -Name 'win31' -Path $win31Exe

Remove-Item -LiteralPath $win31dosboxZip -Force -ErrorAction SilentlyContinue
Remove-Item -LiteralPath $windows311Iso -Force -ErrorAction SilentlyContinue

Write-Host "Win31DOSBox installed cleanly to $desiredRoot. Run 'win31' to launch Windows 3.1."
