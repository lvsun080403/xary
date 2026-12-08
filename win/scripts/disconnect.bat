@echo off
rem ASCII alias of 2-??.bat : proxy off, core keeps running
cd /d "%~dp0"
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0switch-proxy.ps1" off
echo   proxy OFF
timeout /t 2 >nul
