@echo off
setlocal
set "PS=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
"%PS%" -NoProfile -ExecutionPolicy Bypass -File "%~dp0sync-setup.ps1" -Undo
if errorlevel 1 goto finish
echo.
echo   Codex executor relay removed. Xary itself was not stopped or reconfigured.
:finish
pause
