<#
  TALIH-PD1 Cast - power-helper.ps1
  Unofficial power helper for cast scripts built on scrcpy.

  What it does:
    - dim the tablet backlight (screen_brightness = 0) after 60 s without a real touch
    - restore brightness (60) when the tablet touchscreen is touched (getevent)
    - Ctrl+Alt+Up / Ctrl+Alt+Down: adjust THIS PC's monitor brightness by +/-10 (WMI)
    - exit automatically about 6 s after the scrcpy window is gone
    - restore tablet brightness and clean up helper processes on exit

  Keep this file in the same folder as adb.exe and scrcpy.exe.
  Runs with built-in Windows PowerShell 5.1. No admin rights needed.
#>

$ErrorActionPreference = 'SilentlyContinue'

$script:Dir = $PSScriptRoot
if (-not $script:Dir) { $script:Dir = Split-Path -Parent $MyInvocation.MyCommand.Path }
$script:Adb = Join-Path $script:Dir 'adb.exe'
if (-not (Test-Path $script:Adb)) { exit 0 }

$script:IdleSeconds = 60
$script:BrightOn = 60
$script:ScreenDark = $false
$script:LastTouch = Get-Date
$script:GetEventProc = $null
$script:LogPath = Join-Path $env:TEMP 'talih_cast_touch.log'
$script:LogErrPath = Join-Path $env:TEMP 'talih_cast_touch.err'
$script:LogOffset = 0
$script:StartedAt = Get-Date
$script:ScrcpySeen = $false
$script:ScrcpyMissingSince = $null
$script:HkAdjust = 0
$script:Hwnd = [IntPtr]::Zero

# ---- single instance guard (exclude this process itself) ----
$others = Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | Where-Object {
  $_.ProcessId -ne $PID -and $_.CommandLine -and ($_.CommandLine -match 'power-helper\.ps1')
}
if ($others) { exit 0 }

function Invoke-TabletBrightness {
  param([int]$Value)
  & $script:Adb shell settings put system screen_brightness $Value 2>$null | Out-Null
}

function Restart-GetEvent {
  if ($script:GetEventProc -and -not $script:GetEventProc.HasExited) {
    Stop-Process -Id $script:GetEventProc.Id -Force -ErrorAction SilentlyContinue
  }
  & $script:Adb shell "pkill getevent 2>/dev/null; killall getevent 2>/dev/null" 2>$null | Out-Null
  Remove-Item $script:LogPath -Force -ErrorAction SilentlyContinue
  Remove-Item $script:LogErrPath -Force -ErrorAction SilentlyContinue
  $script:LogOffset = 0
  $script:GetEventProc = Start-Process -FilePath $script:Adb `
    -ArgumentList @('shell', 'getevent -lt') `
    -RedirectStandardOutput $script:LogPath `
    -RedirectStandardError $script:LogErrPath `
    -PassThru -WindowStyle Hidden
}

function Test-TouchLog {
  if (-not (Test-Path $script:LogPath)) { return $false }
  $len = (Get-Item $script:LogPath -ErrorAction SilentlyContinue).Length
  if ($null -eq $len -or $len -le $script:LogOffset) { return $false }
  if ($len -gt (2MB)) {
    # log growing too big: rotate getevent
    Restart-GetEvent
    return $false
  }
  $fs = $null
  try {
    $fs = [System.IO.File]::Open($script:LogPath, 'Open', 'Read', 'ReadWrite')
    $null = $fs.Seek($script:LogOffset, 'Begin')
    $readSize = [int][Math]::Min(($len - $script:LogOffset), 65536)
    $buf = New-Object byte[] $readSize
    $n = $fs.Read($buf, 0, $readSize)
    if ($n -gt 0) {
      $script:LogOffset += $n
      $txt = [System.Text.Encoding]::UTF8.GetString($buf, 0, $n)
      if ($txt -match 'ABS_MT_TRACKING_ID|BTN_TOUCH|ABS_MT_POSITION|ABS_X|ABS_Y') { return $true }
    }
  } catch {
  } finally {
    if ($fs) { $fs.Close() }
  }
  return $false
}

function Get-PcBrightness {
  try {
    $m = Get-WmiObject -Namespace 'root/wmi' -Class WmiMonitorBrightness -ErrorAction Stop | Select-Object -First 1
    if ($m) { return [int]$m.CurrentBrightness }
  } catch {}
  return $null
}

function Adjust-PcBrightness {
  param([int]$Delta)
  try {
    $cur = Get-PcBrightness
    if ($null -eq $cur) { return }
    $new = [Math]::Max(0, [Math]::Min(100, $cur + $Delta))
    $m = Get-WmiObject -Namespace 'root/wmi' -Class WmiMonitorBrightnessMethods -ErrorAction Stop | Select-Object -First 1
    if ($m) { $m.WmiSetBrightness(1, $new) | Out-Null }
  } catch {}
}

# ---- hotkeys: Ctrl+Alt+Up / Ctrl+Alt+Down ----
try {
  Add-Type -AssemblyName System.Windows.Forms
  $wfAsm = [System.Windows.Forms.Form].Assembly.Location

  if (-not ('TalihHotkeyWindow' -as [type])) {
    Add-Type -ReferencedAssemblies $wfAsm -TypeDefinition @"
using System;
using System.Windows.Forms;

public class TalihHotkeyWindow : NativeWindow {
  public event Action<int> HotkeyPressed;
  public TalihHotkeyWindow() { CreateHandle(new CreateParams()); }
  protected override void WndProc(ref Message m) {
    if (m.Msg == 0x0312) {
      var h = HotkeyPressed;
      if (h != null) h((int)m.WParam);
    }
    base.WndProc(ref m);
  }
}
"@
  }

  if (-not ('TalihNative' -as [type])) {
    Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;

public static class TalihNative {
  [DllImport("user32.dll", SetLastError=true)]
  public static extern bool RegisterHotKey(IntPtr hWnd, int id, uint fsModifiers, uint vk);
  [DllImport("user32.dll", SetLastError=true)]
  public static extern bool UnregisterHotKey(IntPtr hWnd, int id);
}
"@
  }

  $script:HotkeyWin = New-Object TalihHotkeyWindow
  $script:Hwnd = $script:HotkeyWin.Handle
  $script:HotkeyWin.add_HotkeyPressed({
    param($id)
    if ($id -eq 1) { $script:HkAdjust = 10 }
    elseif ($id -eq 2) { $script:HkAdjust = -10 }
  })

  $mods = [uint32](0x0001 -bor 0x0002 -bor 0x4000)  # ALT | CONTROL | NOREPEAT
  $null = [TalihNative]::RegisterHotKey($script:Hwnd, 1, $mods, [uint32]0x26)  # Up
  $null = [TalihNative]::RegisterHotKey($script:Hwnd, 2, $mods, [uint32]0x28)  # Down
} catch {}

# ---- main loop ----
Invoke-TabletBrightness $script:BrightOn
Restart-GetEvent
$script:LastTouch = Get-Date

try {
  while ($true) {
    try { [System.Windows.Forms.Application]::DoEvents() } catch {}

    if ($script:HkAdjust -ne 0) {
      $delta = $script:HkAdjust
      $script:HkAdjust = 0
      Adjust-PcBrightness $delta
    }

    if (-not $script:GetEventProc -or $script:GetEventProc.HasExited) {
      Restart-GetEvent
      Start-Sleep -Milliseconds 500
      continue
    }

    if (Test-TouchLog) {
      $script:LastTouch = Get-Date
      if ($script:ScreenDark) {
        Invoke-TabletBrightness $script:BrightOn
        $script:ScreenDark = $false
      }
    }

    $idle = ((Get-Date) - $script:LastTouch).TotalSeconds
    if (-not $script:ScreenDark -and $idle -ge $script:IdleSeconds) {
      Invoke-TabletBrightness 0
      $script:ScreenDark = $true
    }

    # exit after the scrcpy window has been closed (allow up to 25 s for it to appear first)
    $sc = Get-Process -Name scrcpy -ErrorAction SilentlyContinue |
      Where-Object { $_.MainWindowHandle -ne 0 } |
      Select-Object -First 1
    if ($sc) {
      $script:ScrcpySeen = $true
      $script:ScrcpyMissingSince = $null
    } else {
      if ($script:ScrcpySeen) {
        if (-not $script:ScrcpyMissingSince) {
          $script:ScrcpyMissingSince = Get-Date
        } elseif (((Get-Date) - $script:ScrcpyMissingSince).TotalSeconds -ge 6) {
          break
        }
      } elseif (((Get-Date) - $script:StartedAt).TotalSeconds -ge 25) {
        break
      }
    }

    Start-Sleep -Milliseconds 120
  }
} finally {
  try { [System.Windows.Forms.Application]::Exit() } catch {}
  if ($script:Hwnd -ne [IntPtr]::Zero) {
    try { [TalihNative]::UnregisterHotKey($script:Hwnd, 1) | Out-Null } catch {}
    try { [TalihNative]::UnregisterHotKey($script:Hwnd, 2) | Out-Null } catch {}
  }
  if ($script:GetEventProc -and -not $script:GetEventProc.HasExited) {
    Stop-Process -Id $script:GetEventProc.Id -Force -ErrorAction SilentlyContinue
  }
  & $script:Adb shell "pkill getevent 2>/dev/null; killall getevent 2>/dev/null" 2>$null | Out-Null
  Invoke-TabletBrightness $script:BrightOn
  Remove-Item $script:LogPath -Force -ErrorAction SilentlyContinue
  Remove-Item $script:LogErrPath -Force -ErrorAction SilentlyContinue
}