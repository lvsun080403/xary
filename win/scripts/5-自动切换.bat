@echo off
setlocal
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0..\win\xary-setup.ps1" -Mode Install
set "rc=%errorlevel%"
if not "%rc%"=="0" echo Xary operation failed. See details above.
pause
exit /b %rc%
