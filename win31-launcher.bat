@echo off
setlocal EnableDelayedExpansion

REM Windows 3.11 Launcher for Win31DOSBox
REM This will be modified by installer to use actual path

set "_WIN31_ROOT=%ChocolateyInstall%\lib\win31dosbox\tools\Win31DOSBox"

REM Verify installation exists
if not exist "%_WIN31_ROOT%\Win31DOSBox.exe" (
    echo.
    echo ERROR: Win31DOSBox installation not found!
    echo Expected location: %_WIN31_ROOT%
    echo.
    echo Checking alternate locations...
    echo.

    REM Try to find it in ProgramData
    set "_ALT_ROOT=C:\ProgramData\chocolatey\lib\win31dosbox\tools\Win31DOSBox"
    if exist "!_ALT_ROOT!\Win31DOSBox.exe" (
        set "_WIN31_ROOT=!_ALT_ROOT!"
        echo Found at: !_WIN31_ROOT!
        echo.
        goto :launch
    )

    REM Try relative to batch file location
    set "_SCRIPT_DIR=%~dp0"
    set "_ALT_ROOT2=!_SCRIPT_DIR!Win31DOSBox"
    if exist "!_ALT_ROOT2!\Win31DOSBox.exe" (
        set "_WIN31_ROOT=!_ALT_ROOT2!"
        echo Found at: !_WIN31_ROOT!
        echo.
        goto :launch
    )

    echo.
    echo Installation not found in any expected location.
    echo Please reinstall the package:
    echo   choco uninstall win31dosbox -y
    echo   choco install win31dosbox -y
    echo.
    pause
    exit /b 1
)

:launch
REM Launch Windows 3.11
echo Launching Windows 3.11 from:
echo   %_WIN31_ROOT%
echo.

cd /d "%_WIN31_ROOT%"
start "" "%_WIN31_ROOT%\Win31DOSBox.exe"

endlocal
