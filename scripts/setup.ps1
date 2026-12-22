<#
  学而思学习机一代（TALIH-PD1）有线投屏 —— 一键部署脚本（Windows PowerShell 5.1）
  非官方开源工具，与学而思 / 好未来无关。

  用法（在仓库根目录执行）：
    powershell.exe -NoProfile -ExecutionPolicy Bypass -File scripts\setup.ps1

  可选参数：
    -TargetDir "D:\XueersiCast"        安装目录（默认 %USERPROFILE%\XueersiCast）
    -ScrcpyZip "C:\path\scrcpy.zip"    使用已下载好的官方 scrcpy Windows x64 压缩包，不走网络
    -ScrcpyVersion "v5.1"              从 GitHub 下载的 scrcpy 版本（默认 v5.1）
    -NoDesktopShortcut                 不创建桌面快捷方式
    -SkipSelfCheck                     部署后不运行自检

  脚本会自动完成：
    1) 下载（或使用本地）官方 scrcpy Windows x64 包
    2) 解压到安装目录
    3) 把本仓库 scripts 里的启动/省电/自检脚本复制进去
    4) 创建桌面快捷方式：学而思投屏（原比例）/ 学而思投屏（16比9满框）
    5) 启动 adb 并运行一次自检

  注意：平板上「打开 USB 调试并点允许」属于 Android 安全机制，电脑端脚本无法代开，
        部署完成后只需在平板上操作这一次；若已开过 USB 调试并授权过本电脑，则无需任何额外步骤。
#>

param(
  [string]$TargetDir = (Join-Path $env:USERPROFILE 'XueersiCast'),
  [string]$ScrcpyZip = '',
  [string]$ScrcpyVersion = 'v5.1',
  [switch]$NoDesktopShortcut,
  [switch]$SkipSelfCheck
)

$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = [System.Text.Encoding]::UTF8 } catch {}
$ProgressPreference = 'SilentlyContinue'

function Write-Step  { param([string]$Msg) Write-Host "==> $Msg" -ForegroundColor Cyan }
function Write-Ok    { param([string]$Msg) Write-Host "    [OK] $Msg" -ForegroundColor Green }
function Write-Warn2 { param([string]$Msg) Write-Host "    [WARN] $Msg" -ForegroundColor Yellow }

$scriptDir = $PSScriptRoot
if (-not $scriptDir) { $scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path }
$repoRoot = Split-Path -Parent $scriptDir

Write-Host ""
Write-Host "======== 学而思学习机一代（TALIH-PD1）有线投屏 - 一键部署 ========" -ForegroundColor Cyan
Write-Host "仓库目录: $repoRoot"
Write-Host "安装目录: $TargetDir"
Write-Host ""

# ---------- 0. 检查仓库脚本是否完整 ----------
$scriptFiles = @(
  'start-original.bat',
  'start-16by9.bat',
  'power-helper.ps1',
  'self-check.bat',
  'self-check.ps1',
  'setup.bat',
  'setup.ps1'
)
foreach ($f in $scriptFiles) {
  $src = Join-Path $scriptDir $f
  if (-not (Test-Path $src)) { throw "缺少脚本文件：$src（请确认完整下载了整个仓库）" }
}

# ---------- 1. 找到或下载 scrcpy 官方包 ----------
$zipToUse = ''
if ($ScrcpyZip) {
  if (-not (Test-Path $ScrcpyZip)) { throw "指定的 scrcpy 压缩包不存在：$ScrcpyZip" }
  $zipToUse = (Resolve-Path $ScrcpyZip).Path
  Write-Step "使用指定的 scrcpy 压缩包：$zipToUse"
} else {
  $localZips = @(Get-ChildItem -Path $repoRoot -Filter 'scrcpy-win64-*.zip' -File -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending)
  if ($localZips.Count -gt 0) {
    $zipToUse = $localZips[0].FullName
    Write-Step "发现仓库目录里的 scrcpy 压缩包，直接使用：$zipToUse"
  }
}

if (-not $zipToUse) {
  if (-not $ScrcpyVersion.StartsWith('v')) { $ScrcpyVersion = 'v' + $ScrcpyVersion }
  $zipToUse = Join-Path $env:TEMP ("scrcpy-win64-" + $ScrcpyVersion + ".zip")
  $url = "https://github.com/Genymobile/scrcpy/releases/download/$ScrcpyVersion/scrcpy-win64-$ScrcpyVersion.zip"
  $downloadOk = $false
  try {
    Write-Step "正在下载官方 scrcpy（$ScrcpyVersion）：$url"
    try { [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 } catch {}
    if (Test-Path $zipToUse) { Remove-Item $zipToUse -Force }
    Invoke-WebRequest -Uri $url -OutFile $zipToUse -UseBasicParsing -TimeoutSec 300
    if ((Test-Path $zipToUse) -and ((Get-Item $zipToUse).Length -gt 1000000)) {
      $downloadOk = $true
    } else {
      Write-Warn2 "下载的文件太小，可能不是有效的 scrcpy 压缩包。"
    }
  } catch {
    Write-Warn2 "从固定版本地址下载失败：$($_.Exception.Message)"
  }

  if (-not $downloadOk) {
    try {
      Write-Step "尝试查询 scrcpy 最新版本..."
      try { [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 } catch {}
      $rel = Invoke-RestMethod -Uri 'https://api.github.com/repos/Genymobile/scrcpy/releases/latest' -TimeoutSec 60 -Headers @{ 'User-Agent' = 'talih-pd1-cast-setup' }
      $asset = @($rel.assets) | Where-Object { $_.name -match '^scrcpy-win64-.*\.zip$' } | Select-Object -First 1
      if ($asset) {
        $latestTag = $rel.tag_name
        $zipToUse = Join-Path $env:TEMP ("scrcpy-win64-" + $latestTag + ".zip")
        Write-Step "正在下载官方 scrcpy（$latestTag）：$($asset.browser_download_url)"
        Invoke-WebRequest -Uri $asset.browser_download_url -OutFile $zipToUse -UseBasicParsing -TimeoutSec 300
        if ((Test-Path $zipToUse) -and ((Get-Item $zipToUse).Length -gt 1000000)) { $downloadOk = $true }
      }
    } catch {
      Write-Warn2 "查询/下载最新版失败：$($_.Exception.Message)"
    }
  }

  if (-not $downloadOk) {
    throw "无法从 GitHub 下载 scrcpy。请先在浏览器下载官方 Windows x64 包（https://github.com/Genymobile/scrcpy/releases），然后重新运行：powershell -NoProfile -ExecutionPolicy Bypass -File scripts\setup.ps1 -ScrcpyZip `"压缩包完整路径`""
  }
  Write-Ok "scrcpy 已下载：$zipToUse"
}

# ---------- 2. 解压并校验 ----------
Write-Step "解压 scrcpy 到临时目录..."
$extractDir = Join-Path $env:TEMP ('scrcpy_extract_' + [guid]::NewGuid().ToString('N'))
if (Test-Path $extractDir) { Remove-Item $extractDir -Recurse -Force }
try {
  Expand-Archive -Path $zipToUse -DestinationPath $extractDir -Force
} catch {
  Add-Type -AssemblyName System.IO.Compression.FileSystem
  [System.IO.Compression.ZipFile]::ExtractToDirectory($zipToUse, $extractDir)
}
$foundScrcpy = Get-ChildItem -Path $extractDir -Filter 'scrcpy.exe' -File -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
if (-not $foundScrcpy) { throw "压缩包里没有找到 scrcpy.exe：$zipToUse（请确认下载的是官方 Windows x64 包）" }
$srcRoot = $foundScrcpy.Directory.FullName
foreach ($must in @('adb.exe', 'scrcpy.exe', 'scrcpy-server')) {
  if (-not (Test-Path (Join-Path $srcRoot $must))) { throw "scrcpy 包不完整，缺少 $must（请从官方 GitHub Releases 下载 Windows x64 包）" }
}
Write-Ok "找到 scrcpy 工具目录：$srcRoot"

# ---------- 3. 安装到目标目录 ----------
Write-Step "安装到：$TargetDir"
if (-not (Test-Path $TargetDir)) { New-Item -ItemType Directory -Path $TargetDir -Force | Out-Null }
Copy-Item -Path (Join-Path $srcRoot '*') -Destination $TargetDir -Recurse -Force
Write-Ok "scrcpy 文件已复制"

Write-Step "复制本仓库脚本..."
foreach ($f in $scriptFiles) {
  Copy-Item -Path (Join-Path $scriptDir $f) -Destination (Join-Path $TargetDir $f) -Force
}
Write-Ok "脚本已复制到 $TargetDir"

foreach ($must in @('scrcpy.exe', 'adb.exe', 'scrcpy-server', 'start-original.bat', 'start-16by9.bat', 'power-helper.ps1', 'self-check.bat', 'self-check.ps1')) {
  if (-not (Test-Path (Join-Path $TargetDir $must))) { throw "安装不完整：$TargetDir 缺少 $must" }
}

if (Test-Path $extractDir) { Remove-Item $extractDir -Recurse -Force -ErrorAction SilentlyContinue }

# ---------- 4. 创建桌面快捷方式 ----------
if (-not $NoDesktopShortcut) {
  Write-Step "创建桌面快捷方式..."
  try {
    $desktop = [Environment]::GetFolderPath('Desktop')
    $ws = New-Object -ComObject WScript.Shell
    $shortcuts = @(
      @{ Name = '学而思投屏（原比例）.lnk'; Bat = 'start-original.bat'; Desc = '学而思学习机一代 有线投屏（原比例）' },
      @{ Name = '学而思投屏（16比9满框）.lnk'; Bat = 'start-16by9.bat'; Desc = '学而思学习机一代 有线投屏（16:9 满框）' }
    )
    foreach ($item in $shortcuts) {
      $sc = $ws.CreateShortcut((Join-Path $desktop $item.Name))
      $sc.TargetPath = Join-Path $TargetDir $item.Bat
      $sc.WorkingDirectory = $TargetDir
      $sc.Description = $item.Desc
      $sc.Save()
    }
    Write-Ok "已创建两个桌面快捷方式"
  } catch {
    Write-Warn2 "创建桌面快捷方式失败（不影响使用，可手动右键 start-original.bat -> 发送到 -> 桌面快捷方式）：$($_.Exception.Message)"
  }
}

# ---------- 5. 启动 adb 并检测设备 ----------
$adb = Join-Path $TargetDir 'adb.exe'
Write-Step "启动 ADB 服务并检测学习机..."
try { $null = (& $adb start-server) 2>&1 } catch {}
$devOut = ''
try { $devOut = (& $adb devices) 2>&1 | Out-String } catch {}
$deviceReady = $false
$deviceState = ''
foreach ($line in ($devOut -split "`r?`n")) {
  if ($line -match '^\S+\s+device\s*$') { $deviceReady = $true; break }
  if ($line -match '^\S+\s+(offline|unauthorized)\s*$') { $deviceState = $matches[1] }
}
if ($deviceReady) { Write-Ok "已发现已授权的学习机" }
elseif ($deviceState) { Write-Warn2 "检测到设备，但状态为 $deviceState（需要在平板上确认 USB 调试授权）" }
else { Write-Warn2 "尚未检测到学习机（还没插线，或平板还没打开 USB 调试）" }

# ---------- 6. 自检 ----------
if (-not $SkipSelfCheck) {
  Write-Step "运行自检..."
  try {
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $TargetDir 'self-check.ps1') -NoPause
  } catch {
    Write-Warn2 "自检运行失败：$($_.Exception.Message)"
  }
}

Write-Host ""
Write-Host "======== 部署完成 ========" -ForegroundColor Green
Write-Host "安装目录：$TargetDir"
Write-Host "启动方式：双击桌面「学而思投屏（原比例）」快捷方式，或运行：$TargetDir\start-original.bat"
if ($deviceReady) {
  Write-Host "状态：学习机已连接并授权，可以直接开始投屏。" -ForegroundColor Green
} else {
  Write-Host "状态：部署已完成，但还没有检测到已授权的学习机。最后只需在平板侧做一次授权（电脑无法代开，这是 Android 安全机制）：" -ForegroundColor Yellow
  Write-Host "  1) 平板：设置 -> 关于设备 / 关于平板 -> 连点「版本号」7 次 -> 返回设置 -> 开发者选项 -> 打开「USB 调试」"
  Write-Host "  2) 用能传数据的 USB 线直连电脑，平板弹窗勾选「一律允许」并点允许"
  Write-Host "  3) 双击 $TargetDir\self-check.bat 复检；显示通过后双击桌面快捷方式即可投屏"
}
Write-Host "项目主页：https://github.com/naonao89-8/talih-pd1-cast"
Write-Host ""