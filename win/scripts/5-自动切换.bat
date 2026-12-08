@echo off
setlocal
cd /d "%~dp0"
set "ROOT=%~dp0"
if exist "%ROOT%..\app\xray.exe" set "ROOT=%~dp0..\"

echo   自动切换守护：每 60s 探测一次，连续不健康按 rank 换节点
echo   先填 auto-nodes.json 与 presets\*.json，Ctrl+C 结束
echo.
powershell -NoProfile -ExecutionPolicy Bypass -File "%ROOT%auto-switch.ps1" -Watch
pause