$ErrorActionPreference = 'SilentlyContinue'

$toolsDir = Split-Path -Parent $MyInvocation.MyCommand.Definition

Write-Host "Uninstalling Win31DOSBox..." -ForegroundColor Cyan

# Remove the shim
Uninstall-BinFile -Name 'win31'

# Clean up files
Write-Host "Removing Win31DOSBox files..." -ForegroundColor Cyan
Remove-Item -Recurse -Force (Join-Path $toolsDir 'Win31DOSBox') -ErrorAction SilentlyContinue
Remove-Item -Force (Join-Path $toolsDir 'win31.bat') -ErrorAction SilentlyContinue
Remove-Item -Force (Join-Path $toolsDir 'Win31DOSBoxSetup.zip') -ErrorAction SilentlyContinue
Remove-Item -Force (Join-Path $toolsDir 'WINDOWS_3.1.ISO') -ErrorAction SilentlyContinue

Write-Host ""
Write-Host "Win31DOSBox has been uninstalled successfully." -ForegroundColor Green
Write-Host ""
