@echo off
setlocal
set "PS=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
"%PS%" -NoProfile -ExecutionPolicy Bypass -File "%~dp0voice-setup.ps1" -Undo
if errorlevel 1 goto finish
"%PS%" -NoProfile -ExecutionPolicy Bypass -File "%~dp0voice-pki.ps1" -Undo
:finish
pause
