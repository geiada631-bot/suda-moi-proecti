@echo off
setlocal

title My RP Server
cd /d "%~dp0"

powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0server_supervisor.ps1"

echo.
echo =================================
echo SERVER SUPERVISOR STOPPED!
echo Exit code: %ERRORLEVEL%
echo =================================

pause