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

# Log file for debugging (early init)
$logFile = Join-Path $toolsDir 'install-log.txt'
New-Item -ItemType File -Path $logFile -Force | Out-Null

# Step 1: Download Win31DOSBox setup package
Write-Host "[1/8] Downloading Win31DOSBox infrastructure (~86 MB)..." -ForegroundColor Cyan
$win31dosboxZip = Join-Path $toolsDir 'Win31DOSBoxSetup.zip'
Get-ChocolateyWebFile `
    -PackageName 'win31dosbox' `
    -FileFullPath $win31dosboxZip `
    -Url $win31dosboxUrl `
    -Checksum '4AC8D06314571F518FB03A4CC8535D431FBA3E57B00FDDFFAF60108AFE498302' `
    -ChecksumType 'sha256'

Write-Host "Download of Win31DOSBoxSetup.zip (85.91 MB) completed." -ForegroundColor Gray
Write-Host $win31dosboxZip -ForegroundColor Gray

# Step 2: Download Windows 3.11 ISO
Write-Host "[2/8] Downloading Windows 3.11 ISO (~9 MB)..." -ForegroundColor Cyan
$windows311Iso = Join-Path $toolsDir 'WINDOWS_3.1.ISO'
Get-ChocolateyWebFile `
    -PackageName 'win31dosbox' `
    -FileFullPath $windows311Iso `
    -Url $windows311IsoUrl `
    -Checksum '927AB5A3AFBED60E28A48D5A7728D3F9CE447178AA279B57A4FEBC42ACA1009B' `
    -ChecksumType 'sha256'

Write-Host "Download of WINDOWS_3.1.ISO (8.54 MB) completed." -ForegroundColor Gray
Write-Host $windows311Iso -ForegroundColor Gray

# Step 3: Extract Win31DOSBox
Write-Host "[3/8] Extracting Win31DOSBox..." -ForegroundColor Cyan
$extractPath = Join-Path $toolsDir 'Win31DOSBox-temp'
if (Test-Path $extractPath) { Remove-Item -Recurse -Force $extractPath }
New-Item -ItemType Directory -Path $extractPath -Force | Out-Null

$sevenZipExe = Join-Path ${env:ProgramFiles} '7-Zip\7z.exe'
if (-not (Test-Path $sevenZipExe)) {
    throw "7-Zip not found at $sevenZipExe. Ensure 7zip.install is installed."
}

# Use 7z to extract (robust in Sandbox)
& $sevenZipExe x -y -o"$extractPath" "$win31dosboxZip" | Out-Null

# Step 4: Normalize directory structure
Write-Host "[4/8] Normalizing directory structure..." -ForegroundColor Cyan

# Find root folder that contains InstallWin31DOSBox.exe
$candidateRoots = Get-ChildItem -Path $extractPath -Directory
$win31Root = $null
foreach ($d in $candidateRoots) {
    if (Test-Path (Join-Path $d.FullName 'InstallWin31DOSBox.exe')) {
        $win31Root = $d.FullName
        break
    }
}
if (-not $win31Root) {
    # Maybe archive extracted flat; check top
    if (Test-Path (Join-Path $extractPath 'InstallWin31DOSBox.exe')) {
        $win31Root = $extractPath
    }
    else {
        # If nested one-level, flatten to Win31DOSBox
        $deep = Get-ChildItem -Path $extractPath -Recurse -Filter 'InstallWin31DOSBox.exe' -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($deep) {
            $win31Root = Split-Path -Parent $deep.FullName
        }
        else {
            Write-Host ""
            Write-Host "ERROR: Could not locate InstallWin31DOSBox.exe after extraction." -ForegroundColor Red
            Write-Host "Contents of temp extract folder:" -ForegroundColor Yellow
            Get-ChildItem $extractPath -Recurse | ForEach-Object { Write-Host "  - $($_.FullName)" -ForegroundColor Gray }
            throw "Win31DOSBox archive structure unexpected."
        }
    }
}

# If root isn't named Win31DOSBox under tools, move it there
$desiredRoot = Join-Path $toolsDir 'Win31DOSBox'
if ($win31Root -ne $desiredRoot) {
    if (Test-Path $desiredRoot) {
        Remove-Item -Recurse -Force $desiredRoot
    }
    Move-Item -Path $win31Root -Destination $desiredRoot -Force
    $win31Root = $desiredRoot
}

# Clean temp folder if it still exists but root moved
if ((Test-Path $extractPath) -and ($extractPath -ne $win31Root)) {
    Remove-Item -Recurse -Force $extractPath -ErrorAction SilentlyContinue
}

Write-Host "    Installation root: $win31Root" -ForegroundColor Gray

# --- Step 5: Stage Windows 3.11 media into SETUP ---
Write-Host "    Extracting / staging Windows 3.11 media..." -ForegroundColor Gray
$setupDir = Join-Path $win31Root 'SETUP'
New-Item -ItemType Directory -Path $setupDir -Force | Out-Null

if (-not (Test-Path -LiteralPath $windows311Iso)) {
    throw "Windows 3.11 ISO not found. Expected at: $windows311Iso"
}

function Test-SetupReady {
    param([string]$dir)
    $files = Get-ChildItem -File $dir -ErrorAction SilentlyContinue
    $hasMany = ($files.Count -ge 10)
    $hasIso = Test-Path (Join-Path $dir 'WINDOWS_3.1.ISO')
    return ($hasMany -or $hasIso)
}

function Invoke-Safely([scriptblock]$sb) {
    try { & $sb; return $true } catch { return $false }
}

$isoStaged = $false

# 1) Mount-DiskImage + copy (works on full hosts)
Write-Host "    Trying Mount-DiskImage..." -ForegroundColor Gray
$isoStaged = Invoke-Safely {
    $m = Mount-DiskImage -ImagePath $windows311Iso -PassThru -ErrorAction Stop
    $d = ($m | Get-Volume).DriveLetter
    Copy-Item -LiteralPath "${d}:\*" -Destination $setupDir -Recurse -Force
    Dismount-DiskImage -ImagePath $windows311Iso | Out-Null
    Add-Content -Path $logFile -Value "ISO staging: Mount-DiskImage (copied files)"
}
if ($isoStaged -and -not (Test-SetupReady $setupDir)) { $isoStaged = $false }

# 2) tar.exe (built-in libarchive)
if (-not $isoStaged) {
    Write-Host "    Trying tar.exe (built-in)..." -ForegroundColor Gray
    $isoStaged = Invoke-Safely {
        $null = & tar --version
        & tar -tf "$windows311Iso" 1>$null 2>$null
        if ($LASTEXITCODE -ne 0) { throw "tar cannot read ISO" }
        & tar -xf "$windows311Iso" -C "$setupDir"
        if ($LASTEXITCODE -ne 0) { throw "tar extract failed" }
        Add-Content -Path $logFile -Value "ISO staging: tar.exe (extracted files)"
    }
    if ($isoStaged -and -not (Test-SetupReady $setupDir)) { $isoStaged = $false }
}

# 3) 7-Zip CLI
if (-not $isoStaged) {
    Write-Host "    Trying 7-Zip CLI..." -ForegroundColor Gray
    $sevenZipExe = Join-Path ${env:ProgramFiles} '7-Zip\7z.exe'
    if (Test-Path $sevenZipExe) {
        $isoStaged = Invoke-Safely {
            & $sevenZipExe x -y -o"$setupDir" "$windows311Iso"
            if ($LASTEXITCODE -ne 0) { throw "7z exit code $LASTEXITCODE" }
            Add-Content -Path $logFile -Value "ISO staging: 7-Zip (extracted files)"
        }
        if ($isoStaged -and -not (Test-SetupReady $setupDir)) { $isoStaged = $false }
    }
}

# 4) ImDisk mount + robocopy
if (-not $isoStaged) {
    Write-Host "    Trying ImDisk mount + copy..." -ForegroundColor Gray
    $imdisk = Get-Command imdisk -ErrorAction SilentlyContinue
    if ($imdisk) {
        $isoStaged = Invoke-Safely {
            & imdisk -a -f "$windows311Iso" -m Z: 2>$null | Out-Null
            try {
                if (-not (Test-Path 'Z:\')) { throw "ImDisk did not mount Z:" }
                & robocopy 'Z:\' "$setupDir" /E /NFL /NDL /NJH /NJS | Out-Null
                Add-Content -Path $logFile -Value "ISO staging: ImDisk (mounted + copied files)"
            }
            finally {
                & imdisk -D -m Z: 2>$null | Out-Null
            }
        }
        if ($isoStaged -and -not (Test-SetupReady $setupDir)) { $isoStaged = $false }
    }
}

# 5) Last resort: place raw ISO so installer can try
if (-not $isoStaged) {
    Write-Host "    All extract methods failed or produced no files. Staging raw ISO..." -ForegroundColor Yellow
    Copy-Item -LiteralPath $windows311Iso -Destination (Join-Path $setupDir 'WINDOWS_3.1.ISO') -Force
    $isoStaged = Test-SetupReady $setupDir
    Add-Content -Path $logFile -Value "ISO staging: raw ISO copied (no extraction)"
}

# Final sanity
if (-not (Test-SetupReady $setupDir)) {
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
Add-Content -Path $logFile -Value "Setup Dir: $setupDir"

# Step 7: Verify critical files exist
$installerExe = Join-Path $win31Root 'InstallWin31DOSBox.exe'
$win31Exe = Join-Path $win31Root 'Win31DOSBox.exe'

if (-not (Test-Path $installerExe)) {
    Write-Host ""
    Write-Host "ERROR: InstallWin31DOSBox.exe not found!" -ForegroundColor Red
    Write-Host "Expected at: $installerExe" -ForegroundColor Red
    Write-Host ""
    Write-Host "Directory contents:" -ForegroundColor Yellow
    Get-ChildItem $win31Root | ForEach-Object { Write-Host "  - $($_.Name)" -ForegroundColor Gray }
    throw "Critical file missing: InstallWin31DOSBox.exe"
}

# Step 8: Run the installer (non-interactive)
Write-Host "[6/8] Running Win31DOSBox installer..." -ForegroundColor Cyan

# Copy staged media into SETUP expected by installer:
# - If we mounted and copied files -> they are already in $setupDir
# - If we only copied ISO -> installer will extract it itself
Add-Content -Path $logFile -Value "Installer path: $installerExe"
Add-Content -Path $logFile -Value ("SETUP contents: " + ((Get-ChildItem -File $setupDir -ErrorAction SilentlyContinue | Select-Object -Expand Name) -join ', '))

# Run the installer and automate the multi-stage GUI interaction.
Write-Host "    Launching InstallWin31DOSBox.exe (this may take several minutes)..." -ForegroundColor Gray

# Start the installer process but don't wait for it yet.
$proc = Start-Process -FilePath $installerExe -WorkingDirectory $win31Root -PassThru

try {
    $wshell = New-Object -ComObject Wscript.Shell

    # --- STAGE 1: Handle the initial confirmation dialog ("Install?") ---
    Write-Host "    Handling initial confirmation..." -ForegroundColor Gray
    Start-Sleep -Seconds 3
    if ($wshell.AppActivate('Install Win31DOSBox')) {
        Start-Sleep -Milliseconds 500
        $wshell.SendKeys('{ENTER}')
        Add-Content -Path $logFile -Value "Stage 1: Sent ENTER to initial confirmation dialog."
    }
    else {
        Add-Content -Path $logFile -Value "Stage 1: WARNING: Could not find 'Install Win31DOSBox' window."
    }

    # --- STAGE 2: Wait for DOSBox-X and handle the internal printer error ---
    Write-Host "    Waiting for DOSBox-X window to appear to handle printer dialog..." -ForegroundColor Gray
    $timeout = 180 # Wait up to 3 minutes for the window
    $foundDosBox = $false
    for ($i = 0; $i -lt $timeout; $i++) {
        # This is the crucial step: we specifically activate the DOSBox-X window
        if ($wshell.AppActivate('DOSBox-X : Windows 3.11')) {
            Start-Sleep -Milliseconds 500
            $wshell.SendKeys('{ENTER}')
            Add-Content -Path $logFile -Value "Stage 2: Sent ENTER to DOSBox-X (printer error) dialog."
            $foundDosBox = $true
            break
        }
        Start-Sleep -Seconds 1
    }
    if (-not $foundDosBox) {
        Add-Content -Path $logFile -Value "Stage 2: WARNING: Timed out waiting for 'DOSBox-X : Windows 3.11' window."
    }

    # --- STAGE 3: Wait for the final "Please wait... OK" dialog and click OK ---
    # This dialog has the same title as the first one, but appears at the end.
    Write-Host "    Waiting for final 'OK' dialog..." -ForegroundColor Gray
    $timeout = 600 # Wait up to 10 minutes for the full installation to finish
    $foundFinalDialog = $false
    for ($i = 0; $i -lt $timeout; $i++) {
        # Check if the main installer process has exited. If so, the final dialog may not appear.
        if ((Get-Process -Id $proc.Id -ErrorAction SilentlyContinue) -eq $null) {
            Add-Content -Path $logFile -Value "Stage 3: Main installer process exited before final dialog was handled. Assuming success."
            $foundFinalDialog = $true # Assume it closed itself
            break
        }

        # This targets the final "OK" box
        if ($wshell.AppActivate('Install Win31DOSBox')) {
            Start-Sleep -Milliseconds 500
            $wshell.SendKeys('{ENTER}')
            Add-Content -Path $logFile -Value "Stage 3: Sent ENTER to final 'OK' dialog."
            $foundFinalDialog = $true
            break
        }
        Start-Sleep -Seconds 1
    }
    if (-not $foundFinalDialog) {
        Add-Content -Path $logFile -Value "Stage 3: WARNING: Timed out waiting for final 'Install Win31DOSBox' dialog."
    }
}
catch {
    Add-Content -Path $logFile -Value "An error occurred while trying to automate the GUI: $_"
}

# Now, wait for the main installer process to gracefully exit.
Wait-Process -Id $proc.Id -Timeout 60 -ErrorAction SilentlyContinue

Add-Content -Path $logFile -Value "Installer exit code: $($proc.ExitCode)"

Add-Content -Path $logFile -Value "--- Installer stdout ---"
Add-Content -Path $logFile -Value $stdOut
Add-Content -Path $logFile -Value "--- Installer stderr ---"
Add-Content -Path $logFile -Value $stdErr
Add-Content -Path $logFile -Value "Installer exit code: $($proc.ExitCode)"

if ($proc.ExitCode -ne 0) {
    Write-Host ""
    Write-Host "ERROR: Win31DOSBox installer reported a non-zero exit code: $($proc.ExitCode)" -ForegroundColor Red
    Write-Host "See log for details: $logFile" -ForegroundColor Yellow
    throw "Installer failed with exit code $($proc.ExitCode)"
}

# Verify Win31DOSBox.exe exists post-install
if (-not (Test-Path $win31Exe)) {
    Write-Host ""
    Write-Host "ERROR: Win31DOSBox.exe not found after installation!" -ForegroundColor Red
    Write-Host "Expected at: $win31Exe" -ForegroundColor Red
    Write-Host ""
    Write-Host "Win31DOSBox directory listing:" -ForegroundColor Yellow
    Get-ChildItem $win31Root -Recurse -File | Select-Object FullName | ForEach-Object { Write-Host "  - $($_.FullName)" -ForegroundColor Gray }
    throw "Install did not produce Win31DOSBox.exe"
}

# Create shim for 'win31' command
Write-Host "[7/8] Creating 'win31' shim..." -ForegroundColor Cyan
$shimTarget = $win31Exe
Install-BinFile -Name 'win31' -Path $shimTarget

# Final output and tips
Write-Host "[8/8] Win31DOSBox installation completed." -ForegroundColor Green
Write-Host ""
Write-Host "You can now run Windows 3.11 by typing:" -ForegroundColor White
Write-Host "  win31" -ForegroundColor Cyan
Write-Host ""
Write-Host "Tips:" -ForegroundColor Cyan
Write-Host "  - Drop a file on Win31DOSBox.exe to open it in Win31 and exit when done." -ForegroundColor White
Write-Host "  - Use the 'Win31DOSBox No Host Drives' shortcut to avoid slow drive scans." -ForegroundColor White
Write-Host "  - Printers: default host printer, PDF to Desktop, Clipboard print available." -ForegroundColor White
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
