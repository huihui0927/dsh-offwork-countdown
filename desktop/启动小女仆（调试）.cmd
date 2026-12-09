@echo off
chcp 65001 >nul
rem Debug launcher: keeps the console so errors are visible
cd /d "%~dp0"
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0OffWorkPet.ps1"
echo.
echo --- exited (code %ERRORLEVEL%) ---
pause
