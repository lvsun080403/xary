@echo off
setlocal
cd /d "%~dp0"
set "ROOT=%~dp0"
if exist "%ROOT%..\app\xray.exe" set "ROOT=%~dp0..\"
if exist "%ROOT%rules\rules.yaml" (notepad "%ROOT%rules\rules.yaml") else (notepad "%~dp0..\rules\rules.yaml")
