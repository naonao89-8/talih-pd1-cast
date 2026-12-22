@echo off
setlocal
cd /d "%~dp0"

if not exist "setup.ps1" (
  echo [ERROR] setup.ps1 not found in this folder.
  pause
  exit /b 1
)

powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0setup.ps1" %*
if errorlevel 1 (
  echo.
  echo [ERROR] Setup failed. Read the message above and try again.
  echo You can also download the official scrcpy Windows x64 zip manually and run:
  echo   powershell.exe -NoProfile -ExecutionPolicy Bypass -File setup.ps1 -ScrcpyZip "C:\path\to\scrcpy-win64-v5.1.zip"
  pause
  exit /b 1
)

echo.
echo Done. You can close this window.
pause
endlocal