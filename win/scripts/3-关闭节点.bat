@echo off
cd /d "%~dp0"
taskkill /f /im xray.exe >nul 2>&1
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0switch-proxy.ps1" off
echo   内核已停止 + 系统代理已关闭
timeout /t 2 >nul