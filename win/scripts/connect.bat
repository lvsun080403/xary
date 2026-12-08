@echo off
rem ASCII alias of 1-??.bat : start core + system proxy on
setlocal
cd /d "%~dp0"
set "ROOT=%~dp0"
if exist "%ROOT%..\app\xray.exe" set "ROOT=%~dp0..\"
if not exist "%ROOT%config.json" (
  echo config.json missing - run build-config.bat first
  pause
  exit /b 1
)
tasklist /fi "imagename eq xray.exe" | find /i "xray.exe" >nul
if errorlevel 1 start "" /min "%ROOT%app\xray.exe" run -c "%ROOT%config.json"
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0switch-proxy.ps1" on
echo.
echo   xray started + system proxy ON (http 127.0.0.1:10810 / socks 127.0.0.1:10809)
echo.
timeout /t 3 >nul
