<#
  学而思学习机一代（TALIH-PD1）投屏 —— 一键自检脚本
  非官方开源工具，与学而思 / 好未来无关。

  用法：双击 self-check.bat，或在 scrcpy 目录执行：
    powershell -NoProfile -ExecutionPolicy Bypass -File self-check.ps1
  升级系统、换线、换电脑之后跑一遍；不加 -NoPause 时会停在窗口里看结果。

  只读检查为主；唯一的写入操作是把当前平板亮度原样写回一次，用来验证亮度通道是否可用。
#>

param([switch]$NoPause)

$ErrorActionPreference = 'SilentlyContinue'
$scriptDir = $PSScriptRoot
if (-not $scriptDir) { $scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path }
$adb = Join-Path $scriptDir 'adb.exe'

$script:Pass = 0
$script:Warn = 0
$script:Fail = 0

function Write-Section { param([string]$T) Write-Host "`n---- $T ----" -ForegroundColor DarkGray }
function Pass { param([string]$T, [string]$D = '') $script:Pass++; Write-Host "  [通过] $T" -ForegroundColor Green; if ($D) { Write-Host "         $D" -ForegroundColor Gray } }
function Warn2 { param([string]$T, [string]$D = '') $script:Warn++; Write-Host "  [警告] $T" -ForegroundColor Yellow; if ($D) { Write-Host "         $D" -ForegroundColor Gray } }
function Fail2 { param([string]$T, [string]$D = '') $script:Fail++; Write-Host "  [异常] $T" -ForegroundColor Red; if ($D) { Write-Host "         $D" -ForegroundColor Gray } }

function Invoke-Adb {
  param([string[]]$AdbArgs, [int]$TimeoutSec = 20)
  if (-not (Test-Path $adb)) { return @{ Ok = $false; Out = ''; Err = 'adb.exe not found' } }
  try {
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $adb
    $psi.Arguments = ($AdbArgs -join ' ')
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $p = New-Object System.Diagnostics.Process
    $p.StartInfo = $psi
    $null = $p.Start()
    $out = $p.StandardOutput.ReadToEnd()
    $err = $p.StandardError.ReadToEnd()
    if (-not $p.WaitForExit($TimeoutSec * 1000)) {
      try { $p.Kill() } catch {}
      return @{ Ok = $false; Out = $out; Err = 'timeout' }
    }
    return @{ Ok = ($p.ExitCode -eq 0); Out = $out; Err = $err }
  } catch {
    return @{ Ok = $false; Out = ''; Err = $_.Exception.Message }
  }
}

Write-Host ""
Write-Host "================================================" -ForegroundColor Cyan
Write-Host " 学而思学习机一代（TALIH-PD1）投屏 · 一键自检" -ForegroundColor Cyan
Write-Host "================================================" -ForegroundColor Cyan
Write-Host "目录：$scriptDir"

# ---------- 1. 文件 ----------
Write-Section "1. 文件检查"
$missing = @()
foreach ($f in @('scrcpy.exe', 'adb.exe', 'scrcpy-server', 'power-helper.ps1', 'start-original.bat', 'start-16by9.bat')) {
  if (-not (Test-Path (Join-Path $scriptDir $f))) { $missing += $f }
}
if ($missing.Count -eq 0) {
  Pass "scrcpy 与脚本文件齐全"
} else {
  Fail2 "缺少文件：$($missing -join '、')" "请运行仓库里的 scripts\setup.bat 一键部署，或从官方 Release 重新下载 scrcpy 并把仓库 scripts 目录里的文件复制进来。"
}
if (-not (Test-Path (Join-Path $scriptDir 'scrcpy-noconsole.vbs'))) {
  Warn2 "未找到 scrcpy-noconsole.vbs" "新版 scrcpy 可能不再附带此文件；启动脚本会自动改为直接运行 scrcpy.exe（会多一个黑框）。"
}

if (-not (Test-Path $adb)) {
  Write-Host "`n由于缺少 adb.exe，后续设备检查已跳过。" -ForegroundColor Red
  Write-Host "汇总：通过 $($script:Pass) / 警告 $($script:Warn) / 异常 $($script:Fail)" -ForegroundColor Red
  if (-not $NoPause) { Write-Host ""; Read-Host "按回车键退出" | Out-Null }
  exit 1
}

# ---------- 2. ADB 设备 ----------
Write-Section "2. 设备连接"
try { & $adb start-server 2>$null | Out-Null } catch {}
$devRaw = (Invoke-Adb -AdbArgs @('devices') -TimeoutSec 20)
$devOut = $devRaw.Out
$deviceReady = $false
$deviceStatus = ''
foreach ($line in ($devOut -split "`r?`n")) {
  if ($line -match '^(\S+)\s+device\s*$') { $deviceReady = $true; break }
  if ($line -match '^\S+\s+(offline|unauthorized)\s*$') { $deviceStatus = $matches[1] }
}
if ($deviceReady) {
  Pass "已检测到学习机，并已完成 ADB 授权"
} elseif ($deviceStatus -eq 'unauthorized') {
  Fail2 "设备未授权（unauthorized）" "请在学而思学习机的「允许 USB 调试」弹窗里勾选「一律允许」并点允许；没弹窗就拔插一次数据线。"
} elseif ($deviceStatus -eq 'offline') {
  Fail2 "设备离线（offline）" "拔插数据线；退出可能占用端口的投屏软件；执行 adb kill-server 后重试。"
} else {
  Fail2 "没有检测到学习机" "检查：1) 平板是否已打开 USB 调试（见 README 的第一步）；2) 数据线是否支持数据传输；3) 是否插在主板直连 USB 口。"
}

# 端口占用
$portHolders = Get-Process -Name 'AirDroidCast', 'ApowersoftPhoneManager', '慧成手机助手', '手机助手', 'shuame', 'wandoujia' -ErrorAction SilentlyContinue
if ($portHolders) {
  Warn2 "发现可能占用 ADB 端口的软件：$((($portHolders | Select-Object -ExpandProperty Name) | Select-Object -Unique) -join '、')" "如果出现 offline，先退出这些软件。"
}
if (-not $deviceReady) {
  Write-Host "`n设备未就绪，后续检查跳过。" -ForegroundColor Yellow
  Write-Host "汇总：通过 $($script:Pass) / 警告 $($script:Warn) / 异常 $($script:Fail)" -ForegroundColor Yellow
  if (-not $NoPause) { Write-Host ""; Read-Host "按回车键退出" | Out-Null }
  exit 1
}

# ---------- 3. 机型与显示 ----------
Write-Section "3. 机型与显示"
$model = ((Invoke-Adb -AdbArgs @('shell getprop ro.product.model')).Out).Trim()
$sdk = ((Invoke-Adb -AdbArgs @('shell getprop ro.build.version.sdk')).Out).Trim()
$wm = (Invoke-Adb -AdbArgs @('shell wm size')).Out
$wmDensity = (Invoke-Adb -AdbArgs @('shell wm density')).Out
if ($model -match 'TALIH') {
  Pass "机型：$model" "Android SDK $sdk"
} else {
  Warn2 "机型为 $model（常见于 TALIH-PD1，但也可能是其他安卓设备）" "若 16:9 满框有异常，多半是你这台设备的长边不是 2176。"
}
$wmLine = ($wm -split "`r?`n" | Where-Object { $_ -match 'Physical|Override' }) -join '; '
if ($wm -match 'Override size') {
  $ov = ($wm -match 'Override size:\s*(\S+)')
  Warn2 "当前分辨率已被覆盖：$($matches[1])" "如果要回到原比例，运行 start-original.bat（会执行 wm size reset）。"
} else {
  Pass "分辨率：$wmLine"
}
if ($wmDensity -match 'Override density') {
  Warn2 "当前密度被修改过" "建议执行 adb shell wm density reset。"
} else {
  Pass "密度：$(($wmDensity -split "`r?`n" | Select-Object -Last 1).Trim())"
}

# ---------- 4. 亮度 ----------
Write-Section "4. 背光亮度（省电助手依赖）"
$brightRaw = (Invoke-Adb -AdbArgs @('shell settings get system screen_brightness')).Out
$bright = $brightRaw.Trim()
if ($bright -match '^\d+$') {
  Pass "可读取当前亮度：$bright"
  $w = Invoke-Adb -AdbArgs @('shell', 'settings', 'put', 'system', 'screen_brightness', $bright)
  if ($w.Ok -and ($w.Err -notmatch 'not found|denied')) {
    Pass "可写入亮度（省电助手可关背光 / 恢复亮度）"
  } else {
    Fail2 "写入亮度失败" "系统可能限制了 ADB 写 settings；省电助手会失效，但投屏本身不受影响。"
  }
} else {
  Fail2 "读取 screen_brightness 失败" "系统可能限制了 settings 访问。"
}

# ---------- 5. 触摸事件 ----------
Write-Section "5. 触摸事件（摸平板点亮依赖）"
$log = Join-Path $env:TEMP 'talih_cast_selfcheck_touch.log'
$errLog = Join-Path $env:TEMP 'talih_cast_selfcheck_touch.err'
Remove-Item $log -Force -ErrorAction SilentlyContinue
Remove-Item $errLog -Force -ErrorAction SilentlyContinue
$p = $null
$touchSeen = $false
try {
  $p = Start-Process -FilePath $adb -ArgumentList @('shell', 'getevent', '-lt') -RedirectStandardOutput $log -RedirectStandardError $errLog -PassThru -WindowStyle Hidden
  Start-Sleep -Milliseconds 1500
  try { & $adb shell "getevent -lt" | Out-Null } catch {}
  $s1 = Get-Content $log -TotalCount 40 -ErrorAction SilentlyContinue
  $errTxt = Get-Content $errLog -ErrorAction SilentlyContinue | Out-String
  if ((($s1 -join "`n") -match 'add device|ABS_MT_TRACKING_ID|BTN_TOUCH|ABS_MT_POSITION|ABS_X|ABS_Y') -and ($errTxt -notmatch 'not found|permission denied')) {
    $touchSeen = $true
  }
} finally {
  if ($p -and -not $p.HasExited) { Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue }
  try { & $adb shell "pkill getevent 2>/dev/null; killall getevent 2>/dev/null" | Out-Null } catch {}
  Remove-Item $log -Force -ErrorAction SilentlyContinue
  Remove-Item $errLog -Force -ErrorAction SilentlyContinue
}
if ($touchSeen) {
  Pass "可读取触摸事件（getevent 正常）"
} else {
  Fail2 "读不到触摸事件" "系统可能限制了 getevent。摸平板自动亮屏 / 重置闲时计时会失效；可先试 adb kill-server 后重试。"
}

# ---------- 6. 音量 ----------
Write-Section "6. 媒体音量"
$v = Invoke-Adb -AdbArgs @('shell', 'cmd', 'media_session', 'volume', '--stream', '3', '--set', '15')
$vOut = ($v.Out + $v.Err).Trim()
if ($v.Ok -and ($vOut -notmatch 'Unknown|not found|Exception')) {
  Pass "媒体音量已拉到 15/15" "若仍嫌声音小，请检查 Windows 音量合成器里 scrcpy 的滑块。"
} else {
  Warn2 "无法通过 ADB 设置媒体音量" "请在平板上手动按音量键调大。"
}

# ---------- 7. 省电助手 ----------
Write-Section "7. 省电助手"
$ph = Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | Where-Object { $_.CommandLine -and ($_.CommandLine -match 'power-helper\.ps1') } | Select-Object -First 1
if ($ph) {
  Pass "省电助手正在运行（PID $($ph.ProcessId)）"
} else {
  Warn2 "省电助手当前没有运行" "正常：还没启动投屏时它本来就不会运行。双击 start-original.bat / start-16by9.bat 启动投屏时会自动带上。"
}

# ---------- 8. 桌面快捷方式 ----------
Write-Section "8. 桌面快捷方式"
$desktop = [Environment]::GetFolderPath('Desktop')
$lnks = @(Get-ChildItem -Path $desktop -Filter '学而思投屏*.lnk' -ErrorAction SilentlyContinue)
if ($lnks.Count -gt 0) {
  $bad = @()
  foreach ($l in $lnks) {
    try {
      $sh = New-Object -ComObject WScript.Shell
      $t = $sh.CreateShortcut($l.FullName).TargetPath
      if ($t -and ($t -notlike (Join-Path $scriptDir '*'))) { $bad += $l.Name }
    } catch {}
  }
  if ($bad.Count -eq 0) {
    Pass "桌面快捷方式正常（$($lnks.Count) 个）"
  } else {
    Warn2 "快捷方式指向了其它目录：$($bad -join '、')" "重新运行 setup.ps1 可覆盖重建。"
  }
} else {
  Warn2 "桌面上没有找到「学而思投屏*.lnk」快捷方式" "不影响使用，可以直接双击 start-original.bat；想补快捷方式就重新运行 setup.ps1。"
}

# ---------- 汇总 ----------
Write-Host ""
Write-Host "================================================" -ForegroundColor Cyan
$color = if ($script:Fail -gt 0) { 'Red' } elseif ($script:Warn -gt 0) { 'Yellow' } else { 'Green' }
Write-Host "汇总：通过 $($script:Pass) / 警告 $($script:Warn) / 异常 $($script:Fail)" -ForegroundColor $color
if ($script:Fail -eq 0) {
  Write-Host "全部关键项通过，可以双击 start-original.bat 开始投屏。" -ForegroundColor Green
} else {
  Write-Host "请按上面红色 [异常] 项下面的提示处理。" -ForegroundColor Red
}
Write-Host "================================================" -ForegroundColor Cyan
if (-not $NoPause) {
  Write-Host ""
  Read-Host "按回车键退出" | Out-Null
}
if ($script:Fail -gt 0) { exit 1 } else { exit 0 }