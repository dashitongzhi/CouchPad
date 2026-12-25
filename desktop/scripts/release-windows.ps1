$ErrorActionPreference = 'Stop'
$desktop = Split-Path -Parent $PSScriptRoot
$repo = Split-Path -Parent $desktop
$distRoot = Join-Path $repo 'dist'
$out = Join-Path $distRoot 'windows'
$zipPath = Join-Path $distRoot 'LazyDeck-Windows-x64.zip'
$iconPath = Join-Path $repo 'assets\icon\lazydeck.ico'

$csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
if (!(Test-Path -LiteralPath $csc)) {
    $csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework\v4.0.30319\csc.exe'
}
if (!(Test-Path -LiteralPath $csc)) {
    throw "C# compiler (csc.exe from .NET Framework 4.x) not found."
}

Push-Location -LiteralPath $desktop
try {
    cargo build --locked --release --target-dir target -p lazydeck-daemon
    if ($LASTEXITCODE -ne 0) { throw "Cargo build failed ($LASTEXITCODE)" }

    New-Item -ItemType Directory -Force -Path $out | Out-Null
    $cscArgs = @(
        '/nologo',
        '/target:winexe',
        '/optimize+',
        '/codepage:65001',
        '/reference:System.Windows.Forms.dll',
        '/reference:System.Drawing.dll',
        '/reference:System.Web.Extensions.dll',
        "/out:$out\LazyDeck.exe"
    )
    if (Test-Path -LiteralPath $iconPath) {
        $cscArgs += "/win32icon:$iconPath"
    }
    $cscArgs += 'scripts\Tray.cs'
    $cscArgs += 'scripts\ControlCenter.cs'

    & $csc @cscArgs
    if ($LASTEXITCODE -ne 0) { throw "Tray build failed ($LASTEXITCODE)" }

    Copy-Item -LiteralPath 'target\release\lazydeck-daemon.exe' -Destination $out -Force

    $readmeText = @"
LazyDeck for Windows (x64)
==========================

快速开始
--------
1. 将本目录完整解压到固定文件夹（保持 LazyDeck.exe 与 lazydeck-daemon.exe 在同一目录）。
2. 双击 LazyDeck.exe 启动托盘应用，系统托盘会出现 LazyDeck 图标。
3. 首次启动如弹出 Windows Defender 防火墙提示，请勾选「专用网络」和「公用网络」并点击允许。
4. 双击托盘图标打开控制中心（或右键 -> 显示配对二维码…），使用手机端 LazyDeck App 扫码即可连接。

常用说明
--------
- 配置文件目录：%LOCALAPPDATA%\LazyDeck\config.yaml（保存后 250ms 自动热重载同步到手机）
- 运行日志文件：%LOCALAPPDATA%\LazyDeck\daemon.log（托盘右键 -> 查看运行日志…）
- 开机自启：托盘右键 -> 勾选「登录时启动」（移动或删除程序前请先取消勾选）
- 蓝牙备用 (BLE)：托盘右键 -> 勾选「启用蓝牙 (BLE)」
- 默认快捷键已针对 Windows 适配：
  * 语音输入：Win + H（并支持手机端枚举与切换 Windows 麦克风输入设备）
  * 切换输入法：Win + Space
  * 聚焦搜索：Win + S
  * 截屏复制：Win + Shift + S
  * 调度中心 / 任务视图：Win + Tab
  * 切换虚拟桌面：三指左右滑动（Win + Ctrl + Left / Right）
"@
    [System.IO.File]::WriteAllText(
        (Join-Path $out 'README-Windows.txt'),
        $readmeText,
        (New-Object System.Text.UTF8Encoding($false))
    )

    if (Test-Path -LiteralPath $zipPath) {
        Remove-Item -LiteralPath $zipPath -Force
    }
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'wifi-direct.ps1') -Destination $out -Force
    Compress-Archive -Path @(
        (Join-Path $out 'wifi-direct.ps1'),
        (Join-Path $out 'LazyDeck.exe'),
        (Join-Path $out 'lazydeck-daemon.exe'),
        (Join-Path $out 'README-Windows.txt')
    ) -DestinationPath $zipPath -Force

    $hash = (Get-FileHash -Algorithm SHA256 -LiteralPath $zipPath).Hash
    $size = (Get-Item -LiteralPath $zipPath).Length
    Write-Output "DIR: $out"
    Write-Output "ZIP: $zipPath ($size bytes)"
    Write-Output "SHA256: $hash"
} finally {
    Pop-Location
}
