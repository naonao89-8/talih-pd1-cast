@echo off
setlocal
cd /d "%~dp0"

if not exist "self-check.ps1" (
  echo [ERROR] self-check.ps1 not found in this folder.
  pause
  exit /b 1
)

powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0self-check.ps1"
endlocal