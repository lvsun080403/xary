@echo off
setlocal
cd /d "%~dp0"
set "ROOT=%~dp0"
if exist "%ROOT%..\app\xray.exe" set "ROOT=%~dp0..\"

if not exist "%ROOT%node.json" (
  if exist "%ROOT%node.example.json" (
    copy "%ROOT%node.example.json" "%ROOT%node.json" >nul
  ) else (
    copy "%~dp0node.example.json" "%ROOT%node.json" >nul
  )
  echo   已从模板生成 node.json，请填入你自己的服务器参数，保存后再运行一次本脚本。
  notepad "%ROOT%node.json"
  pause
  exit /b
)
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0make-config.ps1"
echo.
pause