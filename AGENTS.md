# AGENTS.md — 给 AI Agent 的部署与维护说明

本仓库是**学而思学习机一代（TALIH-PD1，Android 11）**的 Windows 有线投屏工具：用一根 USB 数据线通过开源 scrcpy 把平板投到电脑，并带省电助手、两种比例和一键自检。
非官方项目，与学而思 / 好未来无任何关联；仓库只含原创脚本与文档，不含任何学而思 APK/固件/课程，也不含 scrcpy 二进制（官方 Release 下载）。

当用户说「帮我部署这个 GitHub 仓库到我的 Windows 电脑」「把这个投屏工具装上」时，**按下面步骤执行即可，不需要再调试脚本**。

## 适用条件

- **64 位** Windows 10 / 11（自带 Windows PowerShell 5.1 和 cmd）；32 位不支持
- 用户有一台学而思学习机一代（`TALIH-PD1`），用 USB 数据线连接电脑
- 不需要管理员权限、不需要 Python/Node.js、不需要安装任何付费软件或硬件

## 一键部署（在仓库根目录执行）

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File scripts\setup.ps1
```

可选参数：

- `-TargetDir "D:\XueersiCast"`：指定安装目录（默认 `%USERPROFILE%\XueersiCast`）
- `-ScrcpyZip "C:\path\scrcpy-win64-v5.1.zip"`：用本地已下载的官方 scrcpy Windows x64 压缩包，不联网下载（如果仓库根目录已有 `scrcpy-win64-*.zip` 也会自动使用）
- `-ScrcpyVersion "v5.1"`：指定从 GitHub 下载的 scrcpy 版本（默认 v5.1）
- `-NoDesktopShortcut`：不创建桌面快捷方式
- `-SkipSelfCheck`：部署后不运行自检

`setup.ps1` 会自动完成：

1. 校验仓库 `scripts\` 里的文件是否完整；
2. 从 GitHub 官方 Release 下载 `scrcpy-win64-v5.1.zip`（约 11 MB；失败则尝试最新 Release；也支持本地 zip）；
3. 解压并校验 `scrcpy.exe`、`adb.exe`、`scrcpy-server` 三个核心文件；
4. 安装到目标目录（默认 `%USERPROFILE%\XueersiCast`）；
5. 复制启动/省电/自检脚本到安装目录；
6. 创建桌面快捷方式：「学而思投屏（原比例）.lnk」「学而思投屏（16比9满框）.lnk」；
7. 启动 `adb` 检测设备，并运行 `self-check.ps1 -NoPause`；
8. 打印「部署完成」及下一步提示。

**成功判断**：进程退出码为 0，并且目标目录存在 `scrcpy.exe`、`adb.exe`、`scrcpy-server`、`start-original.bat`、`start-16by9.bat`、`power-helper.ps1`、`self-check.bat`、`self-check.ps1`。
如果输出里有「尚未检测到学习机」或 `unauthorized`，**部署本身是成功的**，只是平板端还没授权，见下一节。

## 唯一不能由电脑自动完成的一步（必须让用户操作平板）

Android 安全机制决定：**必须先在平板上打开 USB 调试并点「允许」**，电脑端无法代开，也不应尝试绕过。

请提醒用户：

1. 学习机：设置 → 关于设备 / 关于平板 → 连续点击「版本号」7 次 → 返回设置 → 开发者选项 → 打开「USB 调试」；
2. 用能传数据的 USB 线直连电脑（别用扩展坞），平板弹窗勾选「一律允许」并点允许；
3. 若之前已经开过 USB 调试并授权过这台电脑，此步可跳过；
4. 双击安装目录的 `self-check.bat` 复检，通过后双击桌面「学而思投屏（原比例）」即可投屏。

## 验证部署

```powershell
$dir = Join-Path $env:USERPROFILE 'XueersiCast'   # 或 -TargetDir 指定的路径
Test-Path (Join-Path $dir 'scrcpy.exe')
& (Join-Path $dir 'adb.exe') devices
```

- `adb devices` 出现 `<序列号>    device` → 已可用，让用户双击桌面快捷方式即可；
- 显示 `unauthorized` → 让用户在平板上点允许；
- 列表为空 → 检查数据线是否支持数据传输、USB 调试是否打开、插的是否主板直连口。

## 给用户的启动方式

- 原比例（推荐默认）：`<安装目录>\start-original.bat` 或桌面「学而思投屏（原比例）」
- 16:9 满框：`<安装目录>\start-16by9.bat` 或桌面「学而思投屏（16比9满框）」
- 回到原比例：再次运行 `start-original.bat`（会执行 `adb shell wm size reset`）
- 自检：`<安装目录>\self-check.bat`

## 故障处理（直接按现象）

| 现象 | 处理 |
|---|---|
| GitHub 下载 scrcpy 失败 | 让用户用浏览器下载官方 `scrcpy-win64-v5.1.zip`，然后 `setup.ps1 -ScrcpyZip "<路径>"`；或把 zip 放仓库根目录后重跑 `setup.ps1` |
| `adb devices` 为空 | 平板未开 USB 调试 / 数据线只能充电 / 插在集线器上；按上一节指导用户 |
| `unauthorized` | 用户在平板上勾「一律允许」；没弹窗就拔插数据线 |
| `offline` | 退出傲软投屏、AirDroid、手机助手等抢 5037 端口的软件；`adb kill-server` 后重新 `adb devices` |
| 没有声音 | 运行 `self-check.bat`（会把媒体音量拉到 15/15），或执行 `adb shell cmd media_session volume --stream 3 --set 15` |
| 双击 bat 没反应 | 确认 `scripts` 文件完整；不要用 UTF-8 保存含中文的 bat；保持仓库原样或改回 GBK/纯 ASCII |
| 快捷方式指向失效 | 重新运行 `setup.ps1`（会覆盖重建快捷方式） |

## 系统更新导致部分功能失效时

- 先运行 `<安装目录>\self-check.bat`，根据 `[异常]` 项定位：`unauthorized` / `offline` / 亮度不可写 / 读不到触摸事件 / 少了 scrcpy 文件；
- 优先处理公开的标准步骤：重新打开 USB 调试、重新授权、关闭抢 5037 端口的软件、重新运行 `setup.ps1`；
- 如果确认是学习机 OTA 更新收紧了 ADB 权限（例如亮度写不进、getevent 被限制），**不要尝试 Root、刷机、降级、破解或绕过系统限制**；告知用户当前系统版本可能不再支持该增强功能，并建议带自检结果到仓库提 Issue；
- 仓库采用中性名称 `talih-pd1-cast`，请勿改成含品牌名的仓库名；品牌名称只用于说明兼容设备。

## 合规红线（不可做）

- 不下载、不打包、不分发学而思 APK、固件、驱动、课程视频、教材、LOGO；
- 不提供 Root、刷机、解锁、绕过 DRM/付费/家长控制的方法；不修改平板的 ADB 授权数据库；
- 只从官方 `https://github.com/Genymobile/scrcpy/releases` 下载 scrcpy，不信任第三方重打包版本；
- 本项目为免费开源的非官方工具，不用于商业售卖或二次打包收费。

项目主页：<https://github.com/naonao89-8/talih-pd1-cast>