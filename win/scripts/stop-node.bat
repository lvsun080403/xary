@echo off
rem ASCII alias of 3-????.bat : kill every xray.exe + proxy off
cd /d "%~dp0"
taskkill /f /im xray.exe >nul 2>&1
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0switch-proxy.ps1" off
echo   xray stopped + proxy OFF
timeout /t 2 >nul
