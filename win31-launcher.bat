@echo off
setlocal EnableDelayedExpansion

REM Windows 3.11 Launcher for Win31DOSBox
REM Launches the pre-installed Windows 3.11 environment

set "_WIN31_ROOT=%ChocolateyInstall%\lib\win31dosbox\tools\Win31DOSBox"

if not exist "%_WIN31_ROOT%\Win31DOSBox.exe" (
    echo ERROR: Win31DOSBox installation not found at:
    echo   %_WIN31_ROOT%
    echo.
    echo Please reinstall the package:
    echo   choco install win31dosbox -y --force
    exit /b 1
)

REM Launch Windows 3.11
cd /d "%_WIN31_ROOT%"
start "" "%_WIN31_ROOT%\Win31DOSBox.exe"

endlocal
