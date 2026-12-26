$ErrorActionPreference = 'Stop'

$toolsDir = Split-Path -Parent $MyInvocation.MyCommand.Definition

$win31dosboxUrl = 'https://mendelson.org/Win31DOSBox.zip'
$win31dosboxSha = 'A4561F49A539606826378C1EFA9BA5A8C7698C9C57660B8D4376233DAFD08117'

$windows311IsoUrl = 'https://archive.org/download/windows-3.1_202011/WINDOWS_3.1.ISO'
$windows311IsoSha = '927AB5A3AFBED60E28A48D5A7728D3F9CE447178AA279B57A4FEBC42ACA1009B'

$logFile = Join-Path $toolsDir 'install-log.txt'
Set-Content -LiteralPath $logFile -Value "=== Win31DOSBox Install Log ($(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')) ==="

# 1. Download Win31DOSBox infrastructure
Write-Host '[1/6] Downloading Win31DOSBox infrastructure...'
$win31dosboxZip = Join-Path $toolsDir 'Win31DOSBoxSetup.zip'
Get-ChocolateyWebFile `
    -PackageName 'win31dosbox' `
    -FileFullPath $win31dosboxZip `
    -Url $win31dosboxUrl `
    -Checksum $win31dosboxSha `
    -ChecksumType 'sha256'

# 2. Download Windows 3.11 ISO
Write-Host '[2/6] Downloading Windows 3.11 ISO...'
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

# 4. Stage Windows 3.11 media into SETUP folder
Write-Host '[4/6] Staging Windows 3.11 installation media...'
$setupDir = Join-Path $desiredRoot 'SETUP'
New-Item -ItemType Directory -Path $setupDir -Force | Out-Null

$staged = $false
$sevenZipCmd = Get-Command '7z.exe' -ErrorAction SilentlyContinue
$sevenZipExe = if ($sevenZipCmd) { $sevenZipCmd.Source } else { Join-Path $env:ProgramFiles '7-Zip\7z.exe' }

if ($sevenZipExe -and (Test-Path -LiteralPath $sevenZipExe)) {
    & $sevenZipExe x -y "-o$setupDir" $windows311Iso | Out-Null
    if ($LASTEXITCODE -eq 0 -and (Get-ChildItem -Path $setupDir -File -ErrorAction SilentlyContinue).Count -ge 10) {
        $staged = $true
        Add-Content -LiteralPath $logFile -Value 'ISO staged via 7-Zip extraction.'
    }
}

if (-not $staged) {
    # InstallWin31DOSBox.exe natively extracts raw ISO files placed in SETUP
    Copy-Item -LiteralPath $windows311Iso -Destination (Join-Path $setupDir 'WINDOWS_3.1.ISO') -Force
    Add-Content -LiteralPath $logFile -Value 'ISO staged as raw WINDOWS_3.1.ISO in SETUP.'
}

# 5. Run InstallWin31DOSBox.exe using its native /verysilent switch
Write-Host '[5/6] Running InstallWin31DOSBox.exe /verysilent (may take several minutes)...'
$installerExe = Join-Path $desiredRoot 'InstallWin31DOSBox.exe'
$win31Exe = Join-Path $desiredRoot 'Win31DOSBox.exe'

$proc = Start-Process -FilePath $installerExe -ArgumentList '/verysilent' -WorkingDirectory $desiredRoot -PassThru
$finished = $proc.WaitForExit(900000) # 15 minute ceiling
if (-not $finished) {
    try { $proc.Kill() } catch {}
    throw 'InstallWin31DOSBox.exe /verysilent timed out after 15 minutes.'
}

$exitCode = $proc.ExitCode
Add-Content -LiteralPath $logFile -Value "InstallWin31DOSBox.exe exit code: $exitCode"
if ($exitCode -ne 0 -and $exitCode -ne -1) {
    throw "InstallWin31DOSBox.exe failed with exit code $exitCode. See $logFile."
}

if (-not (Test-Path -LiteralPath $win31Exe)) {
    throw "Win31DOSBox.exe not found at '$win31Exe' after installation."
}

# 6. Prevent auto-shimming of internal helper executables and create clean 'win31' shim
Write-Host '[6/6] Finalizing shims and cleaning temporary archives...'
Get-ChildItem -Path $desiredRoot -Recurse -Filter '*.exe' | ForEach-Object {
    New-Item -ItemType File -Path "$($_.FullName).ignore" -Force | Out-Null
}

Install-BinFile -Name 'win31' -Path $win31Exe

Remove-Item -LiteralPath $win31dosboxZip -Force -ErrorAction SilentlyContinue
Remove-Item -LiteralPath $windows311Iso -Force -ErrorAction SilentlyContinue

Write-Host "Win31DOSBox installed cleanly to $desiredRoot. Run 'win31' to launch Windows 3.11."
