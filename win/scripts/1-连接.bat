@echo off
setlocal
cd /d "%~dp0"
set "ROOT=%~dp0"
if exist "%ROOT%..\app\xray.exe" set "ROOT=%~dp0..\"

if not exist "%ROOT%config.json" (
  echo   config.json 不存在：先运行 生成配置.bat
  pause
  exit /b 1
)
tasklist /fi "imagename eq xray.exe" | find /i "xray.exe" >nul
if errorlevel 1 start "" /min "%ROOT%app\xray.exe" run -c "%ROOT%config.json"
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0switch-proxy.ps1" on
echo.
echo   xray 已启动 + 系统代理 ON（http 127.0.0.1:10810 / socks 127.0.0.1:10809）
echo.
timeout /t 3 >nul