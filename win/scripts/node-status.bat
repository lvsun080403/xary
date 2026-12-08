@echo off
rem ASCII alias of 6-????.bat : node table with TCP latency and exit IP
setlocal
cd /d "%~dp0"
set "ROOT=%~dp0"
if exist "%ROOT%..\app\xray.exe" set "ROOT=%~dp0..\"
powershell -NoProfile -ExecutionPolicy Bypass -File "%ROOT%auto-switch.ps1" -Status
echo.
pause