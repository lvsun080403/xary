@echo off
cd /d "%~dp0"
if not exist "%~dp0node.json" (
  copy "%~dp0node.example.json" "%~dp0node.json" >nul
  echo   Created node.json from example. Fill in your own values, then run this again.
  notepad "%~dp0node.json"
  pause
  exit /b
)
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0make-config.ps1"
echo.
pause
