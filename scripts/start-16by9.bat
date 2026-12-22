@echo off
setlocal
cd /d "%~dp0"

if not exist "adb.exe" (
  echo [ERROR] adb.exe not found in this folder.
  echo Please download and extract the official scrcpy Windows x64 release here first,
  echo then copy the files from this repo's scripts folder next to scrcpy.exe.
  echo See README.md for details.
  pause
  exit /b 1
)

".\adb.exe" shell wm size 2176x1224

if exist "scrcpy-noconsole.vbs" (
  start "" wscript.exe "scrcpy-noconsole.vbs" --max-size=1600 --max-fps=30 --video-bit-rate=12M --stay-awake "--window-title=Xueersi Tablet 16:9"
) else (
  start "" "scrcpy.exe" --max-size=1600 --max-fps=30 --video-bit-rate=12M --stay-awake "--window-title=Xueersi Tablet 16:9"
)
if exist "power-helper.ps1" (
  start "" /min powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "%~dp0power-helper.ps1"
)
endlocal