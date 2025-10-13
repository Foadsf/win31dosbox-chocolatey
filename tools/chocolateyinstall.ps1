$ErrorActionPreference = 'Stop'

$toolsDir = Split-Path -Parent $MyInvocation.MyCommand.Definition
$packageDir = Split-Path -Parent $toolsDir

Write-Host ""
Write-Host "=============================================================" -ForegroundColor Cyan
Write-Host "  Win31DOSBox Installation - Automated Windows 3.11 Setup" -ForegroundColor Cyan
Write-Host "=============================================================" -ForegroundColor Cyan
Write-Host ""
Write-Host "This will download and install Windows 3.11 automatically." -ForegroundColor Yellow
Write-Host "Installation may take 10-15 minutes. Please be patient..." -ForegroundColor Yellow
Write-Host ""

# URLs and checksums
$win31dosboxUrl = 'https://mendelson.org/Win31DOSBox.zip'
$windows311IsoUrl = 'https://archive.org/download/windows-3.1_202011/WINDOWS_3.1.ISO'

# Step 1: Download Win31DOSBox setup package
Write-Host "[1/8] Downloading Win31DOSBox infrastructure (~86 MB)..." -ForegroundColor Cyan
$win31dosboxZip = Join-Path $toolsDir 'Win31DOSBoxSetup.zip'
Get-ChocolateyWebFile `
    -PackageName 'win31dosbox' `
    -FileFullPath $win31dosboxZip `
    -Url $win31dosboxUrl `
    -Checksum '4AC8D06314571F518FB03A4CC8535D431FBA3E57B00FDDFFAF60108AFE498302' `
    -ChecksumType 'sha256'

# Step 2: Download Windows 3.11 ISO
Write-Host "[2/8] Downloading Windows 3.11 ISO (~9 MB)..." -ForegroundColor Cyan
$windows311Iso = Join-Path $toolsDir 'WINDOWS_3.1.ISO'
Get-ChocolateyWebFile `
    -PackageName 'win31dosbox' `
    -FileFullPath $windows311Iso `
    -Url $windows311IsoUrl `
    -Checksum '927AB5A3AFBED60E28A48D5A7728D3F9CE447178AA279B57A4FEBC42ACA1009B' `
    -ChecksumType 'sha256'

# Step 3: Extract Win31DOSBox
Write-Host "[3/8] Extracting Win31DOSBox..." -ForegroundColor Cyan
$extractPath = Join-Path $toolsDir 'Win31DOSBox-temp'
Get-ChocolateyUnzip -FileFullPath $win31dosboxZip -Destination $extractPath

# Step 4: Find and normalize the directory structure
Write-Host "[4/8] Normalizing directory structure..." -ForegroundColor Cyan
$win31Root = Join-Path $toolsDir 'Win31DOSBox'

# Check if nested (Win31DOSBox\Win31DOSBox)
$nestedDir = Join-Path $extractPath 'Win31DOSBox'
if (Test-Path $nestedDir) {
    Write-Host "    Detected nested structure, flattening..." -ForegroundColor Yellow
    if (Test-Path $win31Root) {
        Remove-Item -Recurse -Force $win31Root
    }
    Move-Item -Path $nestedDir -Destination $win31Root -Force
    Remove-Item -Recurse -Force $extractPath -ErrorAction SilentlyContinue
}
else {
    # Already flat structure
    if (Test-Path $win31Root) {
        Remove-Item -Recurse -Force $win31Root
    }
    Move-Item -Path $extractPath -Destination $win31Root -Force
}

Write-Host "    Installation root: $win31Root" -ForegroundColor Gray

# Step 5: Prepare Windows 3.11 installation files...
Write-Host "    Extracting / staging Windows 3.11 media..." -ForegroundColor Gray
$setupDir = Join-Path $win31Root 'SETUP'
New-Item -ItemType Directory -Path $setupDir -Force | Out-Null

$isoStaged = $false
try {
    # Preferred on full Windows (not Sandbox)
    $mount = Mount-DiskImage -ImagePath $windows311Iso -PassThru -ErrorAction Stop
    $drive = ($mount | Get-Volume).DriveLetter
    Write-Host "    ISO mounted at ${drive}: -> copying files" -ForegroundColor Gray
    Copy-Item -Path "${drive}:\*" -Destination $setupDir -Recurse -Force
    Dismount-DiskImage -ImagePath $windows311Iso | Out-Null
    $isoStaged = $true
    Add-Content -Path $logFile -Value "ISO staging method: Mount-DiskImage (copied files)"
}
catch {
    # Sandbox-safe fallback: DO NOT extract; just provide the ISO to the installer
    Write-Host "    Mount-DiskImage unavailable. Staging raw ISO for installer..." -ForegroundColor Yellow
    Copy-Item -Path $windows311Iso -Destination (Join-Path $setupDir 'WINDOWS_3.1.ISO') -Force
    $isoStaged = $true
    Add-Content -Path $logFile -Value "ISO staging method: Raw ISO copied to SETUP"
}

if (-not $isoStaged) {
    throw "Failed to stage Windows 3.11 media"
}

# Optional sanity: require either many files or the ISO present
$setupFiles = Get-ChildItem $setupDir -File -ErrorAction SilentlyContinue
$hasManyFiles = ($setupFiles.Count -ge 10)
$hasIso = Test-Path (Join-Path $setupDir 'WINDOWS_3.1.ISO')
if (-not ($hasManyFiles -or $hasIso)) {
    throw "SETUP does not contain files nor ISO; media staging failed"
}

# Step 6: Prepare Windows 3.11 installation files
Write-Host "[5/8] Preparing Windows 3.11 installation files..." -ForegroundColor Cyan
$setupDir = Join-Path $win31Root 'SETUP'
if (-not (Test-Path $setupDir)) {
    New-Item -ItemType Directory -Path $setupDir -Force | Out-Null
}

# Log file for debugging
$logFile = Join-Path $toolsDir 'install-log.txt'
$timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"

Add-Content -Path $logFile -Value "=== Installation Log ==="
Add-Content -Path $logFile -Value "Timestamp: $timestamp"
Add-Content -Path $logFile -Value "Tools Dir: $toolsDir"
Add-Content -Path $logFile -Value "Win31 Root: $win31Root"
Add-Content -Path $logFile -Value "Installer: $installerExe"
Add-Content -Path $logFile -Value "Setup Dir: $setupDir"
Add-Content -Path $logFile -Value ""

# Extract ISO contents - use full 7-Zip
Write-Host "    Extracting Windows 3.11 ISO..." -ForegroundColor Gray
try {
    # Method 1: Try mounting (works on regular Windows)
    try {
        $mountResult = Mount-DiskImage -ImagePath $windows311Iso -PassThru -ErrorAction Stop
        $driveLetter = ($mountResult | Get-Volume).DriveLetter

        Write-Host "    ISO mounted at drive ${driveLetter}:" -ForegroundColor Gray

        # Copy all files from mounted ISO to SETUP
        Copy-Item -Path "${driveLetter}:\*" -Destination $setupDir -Recurse -Force

        # Unmount the ISO
        Dismount-DiskImage -ImagePath $windows311Iso | Out-Null
        Write-Host "    ISO extracted via mounting successfully" -ForegroundColor Gray

        Add-Content -Path $logFile -Value "ISO extraction method: Mount-DiskImage"
    }
    catch {
        # Method 2: Use full 7-Zip (works everywhere including Sandbox)
        Write-Host "    Mount-DiskImage not available, using 7-Zip..." -ForegroundColor Yellow

        # Find 7z.exe from the installed 7zip.install package
        $7zipExe = Join-Path $env:ProgramFiles "7-Zip\7z.exe"

        if (-not (Test-Path $7zipExe)) {
            # Alternative location
            $7zipExe = Join-Path ${env:ProgramFiles(x86)} "7-Zip\7z.exe"
        }

        if (Test-Path $7zipExe) {
            Write-Host "    Using 7-Zip to extract ISO..." -ForegroundColor Gray

            # Extract ISO using 7-Zip
            $extractArgs = @('x', "-o$setupDir", $windows311Iso, '-y')
            $process = Start-Process -FilePath $7zipExe -ArgumentList $extractArgs -Wait -PassThru -NoNewWindow

            if ($process.ExitCode -eq 0) {
                Write-Host "    ISO extracted using 7-Zip successfully" -ForegroundColor Gray
                Add-Content -Path $logFile -Value "ISO extraction method: 7-Zip"
            }
            else {
                throw "7-Zip extraction failed with exit code $($process.ExitCode)"
            }
        }
        else {
            throw "7-Zip not found at expected location: $7zipExe"
        }
    }
}
catch {
    Write-Host "    ERROR: Failed to extract ISO: $($_.Exception.Message)" -ForegroundColor Red
    Add-Content -Path $logFile -Value "ISO extraction error: $($_.Exception.Message)"
    throw "Failed to extract Windows 3.11 ISO. Error: $($_.Exception.Message)"
}

# Verify files were extracted
$setupFiles = Get-ChildItem $setupDir -File -ErrorAction SilentlyContinue
if ($setupFiles.Count -lt 10) {
    throw "SETUP folder only has $($setupFiles.Count) files - extraction failed"
}
Write-Host "    Extracted $($setupFiles.Count) files from ISO" -ForegroundColor Gray
Add-Content -Path $logFile -Value "Files extracted to SETUP: $($setupFiles.Count)"

# Step 7: Run the automated installation
Write-Host ""
Write-Host "[6/8] Installing Windows 3.11..." -ForegroundColor Cyan
Write-Host ""
Write-Host "    WARNING: This step takes 5-10 minutes - DO NOT CLOSE!" -ForegroundColor Yellow
Write-Host "    The installer will run in the background." -ForegroundColor Yellow
Write-Host "    You may see DOSBox-X window appear - this is normal." -ForegroundColor Yellow
Write-Host ""

# Try running the installer
try {
    Write-Host "    Launching InstallWin31DOSBox.exe..." -ForegroundColor Gray

    $processInfo = Start-Process -FilePath $installerExe `
        -WorkingDirectory $win31Root `
        -Wait `
        -PassThru `
        -WindowStyle Minimized

    $exitCode = $processInfo.ExitCode
    Add-Content -Path $logFile -Value "Installer exit code: $exitCode"

    Write-Host ""
    Write-Host "    Installer process completed (exit code: $exitCode)" -ForegroundColor Gray
}
catch {
    Add-Content -Path $logFile -Value "ERROR: $($_.Exception.Message)"
    Write-Host "    WARNING: Installer error: $($_.Exception.Message)" -ForegroundColor Yellow
}

# Step 8: Verify installation succeeded
Write-Host ""
Write-Host "[7/8] Verifying installation..." -ForegroundColor Cyan

$windowsDir = Join-Path $win31Root 'C-DRIVE\WINDOWS'
$dosboxExe = Join-Path $win31Root 'DOSBox\DOSBox-X.exe'

# Check for Windows directory
if (Test-Path $windowsDir) {
    $winFiles = Get-ChildItem $windowsDir -File -ErrorAction SilentlyContinue | Measure-Object
    $fileCount = $winFiles.Count

    if ($fileCount -gt 50) {
        Write-Host "    [OK] Windows 3.11 directory found" -ForegroundColor Green
        Write-Host "      Files in Windows directory: $fileCount" -ForegroundColor Gray
        Add-Content -Path $logFile -Value "Windows directory exists: YES with $fileCount files"
    }
    else {
        Write-Host "    [FAIL] Windows directory exists but has only $fileCount files" -ForegroundColor Red
        Write-Host "           Windows 3.11 installation did not complete properly!" -ForegroundColor Red
        Add-Content -Path $logFile -Value "Windows directory exists: YES but only $fileCount files (INCOMPLETE)"

        throw "Windows 3.11 installation incomplete - only $fileCount files in WINDOWS directory (expected 100+)"
    }
}
else {
    Write-Host "    [FAIL] Windows 3.11 directory NOT found" -ForegroundColor Red
    Write-Host "      Expected at: $windowsDir" -ForegroundColor Red
    Add-Content -Path $logFile -Value "Windows directory exists: NO"

    # List what we DO have
    Write-Host ""
    Write-Host "    Directory structure:" -ForegroundColor Yellow
    Get-ChildItem $win31Root -Directory | ForEach-Object {
        Write-Host "      - $($_.Name)\" -ForegroundColor Gray
    }

    throw "Windows 3.11 installation failed - C-DRIVE\WINDOWS not created"
}

# Check for Win31DOSBox.exe
if (Test-Path $win31Exe) {
    Write-Host "    [OK] Win31DOSBox.exe found" -ForegroundColor Green
    Add-Content -Path $logFile -Value "Win31DOSBox.exe exists: YES"
}
else {
    Write-Host "    [FAIL] Win31DOSBox.exe NOT found" -ForegroundColor Red
    Add-Content -Path $logFile -Value "Win31DOSBox.exe exists: NO"
    throw "Win31DOSBox.exe missing after installation"
}

# Check for DOSBox-X
if (Test-Path $dosboxExe) {
    Write-Host "    [OK] DOSBox-X found" -ForegroundColor Green
    Add-Content -Path $logFile -Value "DOSBox-X exists: YES"
}
else {
    Write-Host "    [FAIL] DOSBox-X NOT found" -ForegroundColor Red
    Add-Content -Path $logFile -Value "DOSBox-X exists: NO"
}

# Step 9: Clean up temporary files
Write-Host "[8/8] Cleaning up temporary files..." -ForegroundColor Cyan
Remove-Item -Path $win31dosboxZip -Force -ErrorAction SilentlyContinue
Remove-Item -Path $windows311Iso -Force -ErrorAction SilentlyContinue

# Step 10: Create launcher with correct path
$sourceLauncher = Join-Path $packageDir 'win31-launcher.bat'
$targetLauncher = Join-Path $toolsDir 'win31.bat'

if (Test-Path $sourceLauncher) {
    # Read launcher content
    $launcherContent = Get-Content $sourceLauncher -Raw

    # Replace the path variable with actual path
    $actualPath = $win31Root
    $launcherContent = $launcherContent -replace 'set "_WIN31_ROOT=.*"', "set `"_WIN31_ROOT=$actualPath`""

    # Write modified launcher
    Set-Content -Path $targetLauncher -Value $launcherContent -Force

    Write-Host "    Creating 'win31' command..." -ForegroundColor Cyan
    Install-BinFile -Name 'win31' -Path $targetLauncher

    Add-Content -Path $logFile -Value "Launcher created: YES"
    Add-Content -Path $logFile -Value "Launcher path: $targetLauncher"
}
else {
    Write-Warning "Launcher batch file not found at: $sourceLauncher"
    Add-Content -Path $logFile -Value "Launcher created: NO (source not found)"
}

# Final verification before success message
$finalWindowsDir = Join-Path $win31Root 'C-DRIVE\WINDOWS'
$finalCheck = Get-ChildItem $finalWindowsDir -File -ErrorAction SilentlyContinue | Measure-Object
if ($finalCheck.Count -lt 50) {
    Write-Host ""
    Write-Host "=============================================================" -ForegroundColor Red
    Write-Host "  Installation FAILED - Windows 3.11 Not Properly Installed" -ForegroundColor Red
    Write-Host "=============================================================" -ForegroundColor Red
    Write-Host ""
    Write-Host "The InstallWin31DOSBox.exe did not complete successfully." -ForegroundColor Yellow
    Write-Host "Windows directory has only $($finalCheck.Count) files (expected 100+)." -ForegroundColor Yellow
    Write-Host ""
    Write-Host "Please run the installation manually:" -ForegroundColor Cyan
    Write-Host "  1. Navigate to: $win31Root" -ForegroundColor White
    Write-Host "  2. Double-click: InstallWin31DOSBox.exe" -ForegroundColor White
    Write-Host "  3. Wait for installation to complete" -ForegroundColor White
    Write-Host ""
    throw "Windows 3.11 installation verification failed"
}

# Final summary
Write-Host ""
Write-Host "=============================================================" -ForegroundColor Green
Write-Host "  Windows 3.11 Installation Complete!" -ForegroundColor Green
Write-Host "=============================================================" -ForegroundColor Green
Write-Host ""
Write-Host "To launch Windows 3.11, type:" -ForegroundColor Cyan
Write-Host "  win31" -ForegroundColor Yellow
Write-Host ""
Write-Host "Keyboard Shortcuts:" -ForegroundColor Cyan
Write-Host "  Ctrl-Shift-Alt-V : Paste from Windows clipboard" -ForegroundColor White
Write-Host "  Ctrl-Shift-Alt-C : Copy to Windows clipboard" -ForegroundColor White
Write-Host "  Ctrl-Alt-Enter   : Toggle fullscreen" -ForegroundColor White
Write-Host "  Ctrl-Alt-F1      : Toggle menu bar" -ForegroundColor White
Write-Host ""
Write-Host "Installation Details:" -ForegroundColor Cyan
Write-Host "  Location: $win31Root" -ForegroundColor Gray
Write-Host "  Log file: $logFile" -ForegroundColor Gray
Write-Host ""

Add-Content -Path $logFile -Value ""
Add-Content -Path $logFile -Value "Installation completed successfully"
Add-Content -Path $logFile -Value "Final location: $win31Root"
