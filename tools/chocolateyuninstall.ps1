$ErrorActionPreference = 'SilentlyContinue'

$toolsDir = Split-Path -Parent $MyInvocation.MyCommand.Definition

Write-Host 'Uninstalling Win31DOSBox...'

Uninstall-BinFile -Name 'win31'

Remove-Item -LiteralPath (Join-Path $toolsDir 'Win31DOSBox') -Recurse -Force -ErrorAction SilentlyContinue
Remove-Item -LiteralPath (Join-Path $toolsDir 'win31.bat') -Force -ErrorAction SilentlyContinue
Remove-Item -LiteralPath (Join-Path $toolsDir 'Win31DOSBoxSetup.zip') -Force -ErrorAction SilentlyContinue
Remove-Item -LiteralPath (Join-Path $toolsDir 'WINDOWS_3.1.ISO') -Force -ErrorAction SilentlyContinue
Remove-Item -LiteralPath (Join-Path $toolsDir 'install-log.txt') -Force -ErrorAction SilentlyContinue

Write-Host 'Win31DOSBox has been uninstalled successfully.'
