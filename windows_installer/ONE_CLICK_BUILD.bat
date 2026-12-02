@echo off
title Medi Royal ERP - Fast One-Click Setup Builder

:: Auto-elevate to Administrator if not already running as Admin
net session >nul 2>&1
if %errorlevel% neq 0 goto :Elevate
goto :Elevated

:Elevate
echo Requesting Administrator privileges...
powershell -NoProfile -ExecutionPolicy Bypass -Command "Start-Process -FilePath '%~f0' -Verb RunAs"
exit /b

:Elevated
cd /d "%~dp0"

echo ===================================================
echo   Medi Royal ERP - Fast Build
echo ===================================================
echo.

echo Cleaning any previous C:\MediRoyalERP services/installation...
powershell -NoProfile -ExecutionPolicy Bypass -Command "Stop-Service MediRoyalOdoo, MediRoyalPGSQL -Force -ErrorAction SilentlyContinue; sc.exe delete MediRoyalOdoo 2>$null | Out-Null; sc.exe delete MediRoyalPGSQL 2>$null | Out-Null; Get-Process -Name 'MediRoyalERP' -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue; if (Test-Path 'C:\MediRoyalERP') { cmd /c 'rmdir /s /q C:\MediRoyalERP' }"

powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0prepare_bundle.ps1"
if %errorlevel% neq 0 (
    echo.
    echo [ERROR] Build failed!
    pause
    exit /b 1
)

call :FindISCC
if not "%ISCC%"=="" goto :HaveISCC

echo Inno Setup 6 not found. Installing automatically...
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0install_innosetup.ps1"
call :FindISCC

:HaveISCC
if "%ISCC%"=="" (
    echo [ERROR] Could not auto-install Inno Setup 6. Check internet and re-run.
    pause
    exit /b 1
)

echo.
echo Compiling MediRoyalERP_Setup.exe...
"%ISCC%" "%~dp0MediRoyalERP_Setup.iss"
if %errorlevel% neq 0 (
    echo [ERROR] Inno Setup compilation failed!
    pause
    exit /b 1
)

echo.
echo ===================================================
echo   SUCCESS! Installer ready at:
echo   %~dp0Output\MediRoyalERP_Setup.exe
echo ===================================================
explorer "%~dp0Output"
pause
exit /b 0

:FindISCC
set "ISCC="
if exist "%ProgramFiles(x86)%\Inno Setup 6\ISCC.exe" set "ISCC=%ProgramFiles(x86)%\Inno Setup 6\ISCC.exe"
if exist "%ProgramFiles%\Inno Setup 6\ISCC.exe" set "ISCC=%ProgramFiles%\Inno Setup 6\ISCC.exe"
if exist "%LOCALAPPDATA%\Programs\Inno Setup 6\ISCC.exe" set "ISCC=%LOCALAPPDATA%\Programs\Inno Setup 6\ISCC.exe"
exit /b 0
