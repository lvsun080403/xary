@echo off
cd /d "%~dp0"
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0switch-proxy.ps1" off
echo   系统代理已关闭（内核仍在运行）
timeout /t 2 >nul