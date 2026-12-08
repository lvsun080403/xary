@echo off
rem ASCII alias of 5-????.bat : health-check loop, switch on sustained failure
setlocal
cd /d "%~dp0"
set "ROOT=%~dp0"
if exist "%ROOT%..\app\xray.exe" set "ROOT=%~dp0..\"
powershell -NoProfile -ExecutionPolicy Bypass -File "%ROOT%auto-switch.ps1" -Watch
pause