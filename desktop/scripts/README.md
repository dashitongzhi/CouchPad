# LazyDeck 桌面托盘与 Release 构建

从仓库根目录执行。两端都需要 Rust stable、Cargo 和对应系统的原生编译工具。脚本复用 `desktop/target`，按锁文件构建当前主机架构。重建前退出旧托盘。构建不会启动程序、注册登录项或打包个人配置。

## macOS 13+

安装 Xcode Command Line Tools，运行 `./desktop/scripts/release-macos.sh`。将 `dist/macos/LazyDeck.app` 整体复制到“应用程序”后打开。菜单栏显示手柄图标，包内含守护进程和 AWDL 桥接程序。按系统提示授予所需的辅助功能、局域网和蓝牙权限。脚本优先使用本机 `Apple Development` 证书签名（无可用证书时回退 ad hoc 签名），未做 Developer ID 公证分发。

## Windows 10/11

使用 Rust（MSVC 或 GNU + MinGW 工具链）与 .NET Framework 4.x 自带的 C# 编译器。在 PowerShell 中运行 `& .\desktop\scripts\release-windows.ps1`，会自动在 `dist\windows` 输出 `LazyDeck.exe`、`lazydeck-daemon.exe` 与说明文档，并打包生成 `dist\LazyDeck-Windows-x64.zip`。解压到固定目录后直接双击 `LazyDeck.exe`，双击通知区域图标打开控制中心，右键可直接显示配对码。首次启动可用 `LazyDeck.exe --control-center` 直接进入控制中心。产物未签名。

控制中心包含三个页面。

- **连接与配对** 显示服务状态、已认证链路数、地址与二维码，可复制地址，设置登录启动及蓝牙备用连接。多条链路可能来自同一台手机。
- **触控与服务** 调整灵敏度、自然滚动、电脑名称、广播地址、端口及 mDNS、iPhone USB、Android adb。触控单独保存时热更新，修改服务选项后会重启正在运行的服务。广播地址可选本机私有 IPv4，用于多网卡或移动热点。
- **快捷键与日志** 浏览分组、打开配置文件与目录、查看和复制最近的日志。编辑 YAML 时保留配对令牌。

托盘使用 `%LOCALAPPDATA%\LazyDeck`。配置页使用守护进程的 `--control-info` 获取摘要，原始脚本与配对令牌不在摘要内。

Windows 端默认配置与手势已针对系统原生快捷键适配：任务总览 `Win+Tab`、窗口切换 `Ctrl+Alt+Tab`、显示桌面 `Win+D`、语音输入 `Win+H`、切换输入法 `Win+Space`、截屏 `Win+Shift+S`、三指左右切换虚拟桌面 `Win+Ctrl+Left/Right`，并支持通过 Windows Core Audio / MMDevice 枚举和切换麦克风输入设备。Android 插线后授权 USB 调试，在 PowerShell 运行 `adb reverse tcp:19421 tcp:19420`，对应手机 USB 端口和电脑 LAN 端口。

## 日常使用

- 启动托盘即启动它管理的服务。请先停止手动运行的旧实例，避免端口冲突。菜单显示子进程状态，异常退出后可查看退出码。停止服务会保留托盘，退出 LazyDeck 会一并停止子进程。Windows 停止操作直接结束该子进程。
- “打开配置目录…”指向 macOS 的 `~/Library/Application Support/LazyDeck` 或 Windows 的 `%LOCALAPPDATA%\LazyDeck`。首次运行会创建 config.yaml。要沿用已有配对，请在首次启动前把原 config.yaml 放入该目录。文件含配对密钥，请勿分享。
- 服务运行后，选择“显示配对二维码…”，用手机 LazyDeck 扫码，完成后关闭窗口。无需终端。二维码包含配对密钥，请勿分享、截图或录屏。托盘通过匿名管道读取守护进程 `--pairing-qr-only` 返回的 0/1 矩阵并在内存绘制，不保存图片或明文密钥副本。该模式只读已有配置，不启动监听。配对信息来自当前磁盘配置，修改端口或密钥后请重启服务再扫码。
- “登录时启动”默认不注册。仅点击该项才会切换，再点一次可撤销。macOS 使用 SMAppService，若显示待批准，请在系统设置的登录项中确认。Windows 使用当前用户的 `HKCU\Software\Microsoft\Windows\CurrentVersion\Run` 下的 LazyDeckTray 值，系统禁用启动项时以系统设置为准。移动或卸载前先取消勾选。

## 可选 BLE

点击“启用蓝牙 (BLE)”切换扫描，默认关闭。运行中切换会重启服务并短暂断开连接，已停止时下次启动生效。勾选代表已请求启用扫描，连接还需要系统蓝牙和权限。托盘通过配置目录里的空文件 `ble.enabled` 记住选择，仅启用时传入 `--ble`。此设置与登录自启独立。

手机作为外设，电脑作为中心设备。传输由守护进程处理。

| 用途 | UUID |
| --- | --- |
| 服务 | 68000001-8e22-4b11-9c33-123456789abc |
| 手机接收，电脑 Write Without Response | 68000002-8e22-4b11-9c33-123456789abc |
| 手机发送，电脑订阅 Notify | 68000003-8e22-4b11-9c33-123456789abc |

订阅成功后电脑先发 challenge。双向传输原始连续字节流，每片最多 20 字节，最后一片可以更短。分片不添加额外头部，接收方按顺序拼接，分片边界不代表消息边界。

## GitHub Release 发布清单

每次发布新版本时，**必须同时构建并上传以下四端安装包**（即使移动端协议向后兼容也不可省略）：

| 平台 | 资产文件名 | 构建方式 |
| --- | --- | --- |
| macOS (arm64) | `LazyDeck-macOS-arm64.dmg` | `./desktop/scripts/release-macos.sh` 生成 `dist/macos/LazyDeck.app` 后打包为 `.dmg` |
| Windows (x64) | `LazyDeck-Windows-x64.zip` | 在 Windows 运行 `.\desktop\scripts\release-windows.ps1` 生成 `dist\LazyDeck-Windows-x64.zip` |
| iOS | `LazyDeck-iOS.ipa` | 在 `mobile/` 运行 `flutter build ios --release --build-name=<VER> --build-number=<NUM>`，将 `build/ios/iphoneos/Runner.app` 打包为 `Payload/Runner.app` 并压缩为 `dist/LazyDeck-iOS.ipa` |
| Android | `LazyDeck-Android.apk` | 在 `mobile/` 运行 `flutter build apk --release --build-name=<VER> --build-number=<NUM>`，复制 `build/app/outputs/flutter-apk/app-release.apk` 为 `dist/LazyDeck-Android.apk` |

发布后核验：
1. 用 `gh release view <TAG> --json assets` 确认四端资产均已处于 `uploaded` 状态且 SHA256 与本地一致。
2. 确认 Release 说明已覆盖 macOS、Windows、iOS、Android 四端安装指引，并与 `README.md` / `README_EN.md` 下载表格保持一致。
