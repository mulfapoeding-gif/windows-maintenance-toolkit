@echo off
rem ---------------------------------------------------------------------------
rem  Manual launcher for daily-tune.ps1
rem  Double-click (or use the desktop shortcut) to run the maintenance now.
rem  It re-launches itself elevated, then streams the script output in the window.
rem ---------------------------------------------------------------------------
setlocal enableextensions
set "SCRIPT=%~dp0daily-tune.ps1"

if not exist "%SCRIPT%" (
    echo Could not find daily-tune.ps1 next to this launcher:
    echo   %SCRIPT%
    echo.
    pause
    exit /b 1
)

rem --- Already elevated? Run the script here so the output is visible. --------
net session >nul 2>&1
if not errorlevel 1 goto :run

echo Requesting administrator rights...
powershell -NoProfile -ExecutionPolicy Bypass -Command "Start-Process -FilePath 'cmd.exe' -Verb RunAs -ArgumentList '/k','\"%~f0\" nopause'"
if errorlevel 1 (
    echo.
    echo Elevation was cancelled - nothing was changed.
    pause
)
exit /b 0

:run
rem Elevated processes start in System32 - move to the script folder.
cd /d "%~dp0"
echo ==========================================================
echo   Windows performance maintenance - manual run
echo   %DATE% %TIME%
echo ==========================================================
echo.
powershell -NoProfile -ExecutionPolicy Bypass -File "%SCRIPT%" -Console
set "RC=%errorlevel%"
echo.
echo ----------------------------------------------------------
if "%RC%"=="0" (
    echo Finished successfully.
) else (
    echo Finished with exit code %RC% - see the log below.
)
echo Log folder: %~dp0  ^(daily-tune-^<date^>.log^)
echo ----------------------------------------------------------
if /i not "%~1"=="nopause" pause
exit /b %RC%
