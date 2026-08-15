@echo off
rem Hermes Gateway 실행 (더블클릭용)
cd /d "%~dp0"
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0Start-HermesGateway.ps1"
if errorlevel 1 pause
