@echo off
setlocal
set "PS=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
"%PS%" -NoProfile -ExecutionPolicy Bypass -File "%~dp0sync-setup.ps1"
if errorlevel 1 goto finish
echo.
echo   Codex executor relay verified. Keep the 1.9.0 watchdog running.
:finish
pause
