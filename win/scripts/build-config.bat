@echo off
rem ASCII alias of ????.bat : create node.json, then merge into config.json
setlocal
cd /d "%~dp0"
set "ROOT=%~dp0"
if exist "%ROOT%..\app\xray.exe" set "ROOT=%~dp0..\"
if not exist "%ROOT%node.json" (
  copy "%~dp0node.example.json" "%ROOT%node.json" >nul
  echo   Created node.json from example. Fill in your own values, then run this again.
  notepad "%ROOT%node.json"
  pause
  exit /b
)
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0make-config.ps1"
echo.
pause
