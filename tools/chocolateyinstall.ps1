$ErrorActionPreference = 'Stop'

$toolsDir = Split-Path -Parent $MyInvocation.MyCommand.Definition
$packageDir = Split-Path -Parent $toolsDir

Write-Host "Starting Win31DOSBox installation..." -ForegroundColor Cyan
Write-Host "This will download and install Windows 3.11 automatically." -ForegroundColor Yellow
Write-Host ""

# URLs and checksums
$win31dosboxUrl = 'https://mendelson.org/Win31DOSBox.zip'
$windows311IsoUrl = 'https://archive.org/download/windows-3.1_202011/WINDOWS_3.1.ISO'

# Download Win31DOSBox setup package
Write-Host "Downloading Win31DOSBox infrastructure..." -ForegroundColor Cyan
$win31dosboxZip = Join-Path $toolsDir 'Win31DOSBoxSetup.zip'
Get-ChocolateyWebFile `
    -PackageName 'win31dosbox' `
    -FileFullPath $win31dosboxZip `
    -Url $win31dosboxUrl `
    -Checksum '4AC8D06314571F518FB03A4CC8535D431FBA3E57B00FDDFFAF60108AFE498302' `
    -ChecksumType 'sha256'

# Download Windows 3.11 ISO
Write-Host "Downloading Windows 3.11 installation files..." -ForegroundColor Cyan
$windows311Iso = Join-Path $toolsDir 'WINDOWS_3.1.ISO'
Get-ChocolateyWebFile `
    -PackageName 'win31dosbox' `
    -FileFullPath $windows311Iso `
    -Url $windows311IsoUrl `
    -Checksum '927AB5A3AFBED60E28A48D5A7728D3F9CE447178AA279B57A4FEBC42ACA1009B' `
    -ChecksumType 'sha256'

# Extract Win31DOSBox
Write-Host "Extracting Win31DOSBox..." -ForegroundColor Cyan
$extractPath = Join-Path $toolsDir 'Win31DOSBox'
Get-ChocolateyUnzip -FileFullPath $win31dosboxZip -Destination $extractPath

# Find the actual Win31DOSBox folder (in case it's nested)
$win31Root = $extractPath
$nestedDir = Get-ChildItem -Path $extractPath -Directory | Where-Object { $_.Name -like 'Win31DOSBox*' } | Select-Object -First 1
if ($nestedDir) {
    $win31Root = $nestedDir.FullName
}

# Copy Windows 3.11 ISO to SETUP folder
Write-Host "Preparing Windows 3.11 installation files..." -ForegroundColor Cyan
$setupDir = Join-Path $win31Root 'SETUP'
if (-not (Test-Path $setupDir)) {
    New-Item -ItemType Directory -Path $setupDir -Force | Out-Null
}
Copy-Item -Path $windows311Iso -Destination (Join-Path $setupDir 'WINDOWS_3.1.ISO') -Force

# Run the automated installation
Write-Host ""
Write-Host "Installing Windows 3.11... (this may take 5-10 minutes)" -ForegroundColor Yellow
Write-Host "Please wait while Windows 3.11 is being installed..." -ForegroundColor Yellow
Write-Host ""

$installerExe = Join-Path $win31Root 'InstallWin31DOSBox.exe'
if (-not (Test-Path $installerExe)) {
    throw "InstallWin31DOSBox.exe not found at: $installerExe"
}

# Run installer silently
$installProcess = Start-Process -FilePath $installerExe -WorkingDirectory $win31Root -Wait -PassThru -WindowStyle Hidden

if ($installProcess.ExitCode -ne 0 -and $installProcess.ExitCode -ne $null) {
    Write-Warning "Installer returned exit code: $($installProcess.ExitCode)"
    Write-Host "Installation may have completed successfully despite the exit code." -ForegroundColor Yellow
}

# Verify installation
$win31Exe = Join-Path $win31Root 'Win31DOSBox.exe'
if (-not (Test-Path $win31Exe)) {
    throw "Installation failed: Win31DOSBox.exe not found"
}

$windowsDir = Join-Path $win31Root 'C-DRIVE\WINDOWS'
if (-not (Test-Path $windowsDir)) {
    Write-Warning "Windows directory not found. Installation may be incomplete."
}

# Clean up downloaded files
Write-Host "Cleaning up temporary files..." -ForegroundColor Cyan
Remove-Item -Path $win31dosboxZip -Force -ErrorAction SilentlyContinue
Remove-Item -Path $windows311Iso -Force -ErrorAction SilentlyContinue

# Copy launcher to tools directory
$sourceLauncher = Join-Path $packageDir 'win31-launcher.bat'
$targetLauncher = Join-Path $toolsDir 'win31.bat'

if (Test-Path $sourceLauncher) {
    Copy-Item -Path $sourceLauncher -Destination $targetLauncher -Force
    Write-Host "Creating 'win31' command..." -ForegroundColor Cyan
    Install-BinFile -Name 'win31' -Path $targetLauncher
}

Write-Host ""
Write-Host "════════════════════════════════════════════════════════" -ForegroundColor Green
Write-Host "  Windows 3.11 installation complete!" -ForegroundColor Green
Write-Host "════════════════════════════════════════════════════════" -ForegroundColor Green
Write-Host ""
Write-Host "To launch Windows 3.11, simply type:" -ForegroundColor Cyan
Write-Host "  win31" -ForegroundColor Yellow
Write-Host ""
Write-Host "Keyboard shortcuts:" -ForegroundColor Cyan
Write-Host "  Ctrl-Shift-Alt-V : Paste from Windows clipboard" -ForegroundColor White
Write-Host "  Ctrl-Shift-Alt-C : Copy to Windows clipboard" -ForegroundColor White
Write-Host "  Ctrl-Alt-Enter   : Toggle fullscreen" -ForegroundColor White
Write-Host "  Ctrl-Alt-F1      : Toggle menu" -ForegroundColor White
Write-Host ""
Write-Host "Installation location:" -ForegroundColor Cyan
Write-Host "  $win31Root" -ForegroundColor White
Write-Host ""
