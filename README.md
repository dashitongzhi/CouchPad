<div align="center">
  <img src="assets/icon/couchpad-icon-b-1024.png" width="96" height="96" alt="CouchPad Icon" style="border-radius: 22px;" />
  <h1>CouchPad</h1>
  <p><strong>给 ADE 补上最后一块补丁</strong></p>
  <p>零公网中转、超低延迟的手机遥控 MacBook 控制台 — 将你的 iPhone 变成一块自带 4×3 自定义快捷键区的 Force Touch 触控板</p>
  <p>
    <strong>简体中文</strong> · <a href="README_EN.md">English</a>
  </p>
  <p>
    <code>iOS (Flutter + Swift Native)</code> ·
    <code>macOS (Rust Daemon + Menu Bar App)</code> ·
    <code>USB / AWDL / LAN / BLE</code> ·
    <code>Zero Cloud Relay</code>
  </p>
</div>

---

## 界面预览

支持 **深空黑** 与 **经典银** 两套 MacBook Pro 硬件外观一键切换，采用纯光学明度分层（零伪噪点）、内凹剪刀脚键帽与对称圆角 CNC 触控板设计：

<p align="center">
  <img src="assets/icon/couchpad-mac-realism.png" width="760" alt="CouchPad Space Black & Classic Silver UI Preview" />
</p>

---

## 核心特性

### 1. 自由编排快捷键区 + Mac 核心功能键 + 文字直输
- **4×3 俄罗斯方块主控台（最多 12 格）**：点击右上角编排按钮或长按任意键帽即可进入编辑模式，支持 `1×1` ~ `4×3` 自由拖动移位、互换位置、四向智能缩放（严格零重叠碰撞检测）。
- **底部常驻 Mac 核心键**：内置 `esc`、`tab ⇥`、`space`、`delete ⌫`、`return ⏎` 与经典 **倒 T 方向键**，单手拇指触手可及。
- **顶部键盘直输与剪贴板一键粘贴**：连接后点击状态栏键盘图标，可直接向 Mac 当前光标处输入任意长中英文/代码/表情（自动 UTF-16 分片无损注入）或一键发送 iPhone 剪贴板。
- **可拖拽比例拉手条**：上下拖动中缝拉手条自由调节键盘区与触控板占比（30%–72%），双击复位并自动持久化。
- **声明式热重载（支持 AI Agent 定制）**：所有快捷动作由电脑端 `desktop/config.yaml` 驱动，保存后 **250ms 内自动热同步**到 iPhone，无需重编 App。

### 2. 完整 macOS 多指触控板 + 模拟拖动 + 分级触感
- **防单手握持误触**：自动屏蔽左右边缘与底部边缘手掌误触，双指右键需 120ms 同步落指与合理指距，避免单手操作误触发右键。
- **双模式模拟左键拖动**：支持**单指原地长按 0.38 秒**或**双击第二下不抬起**进入拖拽锁定（震动反馈 + 橙色边框 + 顶部「拖拽锁定」提示），轻松拖窗口、划选文字、拖文件。
- **完整 13 项 macOS 手势**：

| 手势 | 对应 macOS 操作 |
| --- | --- |
| 单指滑动 / 轻点 / 双击 | 移动光标 / 左键单击 / 左键双击 |
| **单指原地长按 0.38s** 或 **双击按住滑** | **按住左键拖拽（拖窗口 / 划选文本）** |
| 双指同时轻点 | 右键单击 |
| 双指滑动 | 平滑惯性双轴滚动（支持自然滚动开关） |
| 双指捏合 / 张开 | 放大 / 缩小（`⌘+` / `⌘-`） |
| 三指轻点 | 查词 / 查询（`⌃⌘D`） |
| 三指上滑 / 下滑 | 调度中心 / 应用窗口 |
| 三指左滑 / 右滑 | 切换上一个 / 下一个桌面 |
| 四指张开 / 捏合 | 显示桌面 / 聚焦搜索 |

### 3. 双模式智能语音输入
- **Mac 麦克风模式**：通过 macOS CoreAudio API **实时自动枚举**当前 Mac 接入的所有音频输入设备（内置麦、外接无线麦、虚拟声卡等），支持在手机端一键切换输入设备；并自动识别当前输入法触发对应语音听写快捷键（豆包/ABC → `Fn`、微信输入法 → `左 Ctrl`、Chatterfly → `左 Option`、Apple 拼音 → `F5`）。
- **iPhone 麦克风模式**：调用 iOS 原生 `SFSpeechRecognizer`（支持自动标点与随时取消/发送）实时流式语音识别，识别结果无损注入到 Mac 当前光标处，躺得再远也能清晰输入。

### 4. Apple 原生近场多通道直连与菜单栏托盘

- **无感优先级切换（`USB → AWDL 近场无线 → LAN → BLE 备用`）**：新通道通过 HMAC 挑战应答鉴权后平滑接管，不会在握手失败时打断当前连接；iPhone 锁屏唤醒后 0.65 秒内快速探活并秒连恢复。
- **AWDL 类 AirDrop 近场直连**：基于 Apple `Network.framework`（`includePeerToPeer = true`）发现并优先连接 Mac 的 `CouchPad-AWDL` 桥接服务，绕开路由器 AP 隔离，无需走 AirDrop 文件分享弹窗。
- **USB 零延迟直连**：基于 macOS 系统级 `usbmuxd` 自动监听插拔并直通 iPhone 本地端口，延迟 `< 1 ms`。
- **macOS 原生菜单栏应用（`CouchPad.app`）**：实时显示 iPhone 连接通道状态、辅助功能权限自检与一键跳转授权、菜单栏内存绘制配对二维码、快捷打开 `config.yaml` 与开机自启（`SMAppService`）；媒体控制采用原生 `NSEvent` 硬件媒体键（播放/暂停、上下曲、音量、亮度），不抢焦点、不误触输入。

---

## 快速开始（macOS + iOS）

> **说明**：CouchPad 当前主力支持 **macOS（13.0+）电脑端 + iOS 手机端**。你可以直接下载预编译包或从源码一键构建。

### 方式一：下载预编译安装包

前往 [GitHub Releases](https://github.com/dashitongzhi/CouchPad/releases/latest) 下载：

| 平台 | 安装包 | 说明 |
| --- | --- | --- |
| **macOS（电脑端）** | `CouchPad-macOS-arm64.dmg` / `CouchPad.app` | 拖入「应用程序」打开；在菜单栏点击图标授予**辅助功能**权限，打开「显示配对二维码…」供 iPhone 扫码 |
| **iOS（手机端）** | `CouchPad-iOS.ipa` | 使用 AltStore / SideStore / Sideloadly 签名安装，或按下方用 Xcode 直接装入真机 |

### 方式二：从源码构建部署

#### 1. 构建 macOS 菜单栏应用与守护进程

前置依赖：[Rust toolchain](https://rustup.rs/)、Xcode Command Line Tools（`swiftc`）。

```bash
# 一键构建包含守护进程、AWDL 桥接与菜单栏图标的完整 CouchPad.app
./desktop/scripts/release-macos.sh
open dist/macos/CouchPad.app
```

也可直接在终端运行守护进程调试（首次启动自动生成 `desktop/config.yaml` 并在终端打印配对二维码）：

```bash
cd desktop
swiftc -O crates/couchpad-transport/swift/awdl_bridge.swift -o target/release/couchpad-awdl-bridge
cargo run --release --bin couchpad-daemon
```

#### 2. 构建并覆盖安装 iPhone 端

前置依赖：[Flutter SDK](https://flutter.dev/)（3.27+）、Xcode（iOS 真机签名）。

```bash
cd mobile
flutter pub get
flutter build ios --release

# 使用 devicectl 原地覆盖安装（保留已保存的配对 Token 与 4×3 自定义布局）
xcrun devicectl device install app --device <YOUR_IPHONE_UDID> build/ios/iphoneos/Runner.app
```

> **提示**：查询真机 UDID 可运行 `xcrun devicectl list devices`。

---

## 自定义快捷键与 AI Agent 集成

编辑 `desktop/config.yaml` 保存后 **250ms 内自动热重载并同步到手机**，支持 `open_url`、`hotkey`、`shell`（仅本机按 ID 执行，命令文本绝不下发手机端）、`media` 四类动作。修改后可用以下命令校验语法：

```bash
cd desktop && ./target/release/couchpad-daemon --validate
```

如果你使用 AI Coding Agent（Claude Code / Codex / Antigravity 等），直接让它阅读仓库根目录的 [AGENTS.md](AGENTS.md) 即可自动帮你增删改快捷键配置。完整协议与架构详见 [docs/DESIGN.md](docs/DESIGN.md)。

---

## 目录结构

```text
CouchPad/
├── desktop/                     # Rust 桌面守护进程 Workspace
│   ├── crates/
│   │   ├── couchpad-protocol/   # 二进制+JSON 混合帧协议 & HMAC-SHA256 鉴权
│   │   ├── couchpad-input/      # macOS CGEvent / CoreAudio / Carbon TIS & Windows 输入注入
│   │   ├── couchpad-transport/  # LAN + mDNS / usbmuxd / Swift AWDL Bridge
│   │   └── couchpad-daemon/     # 主守护进程、config.yaml 热重载、会话管理
│   ├── scripts/android-usb.sh   # Android adb reverse 辅助脚本
│   └── config.example.yaml      # 快捷键配置模板
├── mobile/                      # Flutter 客户端（iOS / Android）
│   ├── ios/Runner/              # 原生 AWDL Channel & iOS Speech Channel
│   └── lib/
│       ├── app/                 # 状态管理、深空黑/经典银主题配色
│       ├── protocol/            # 帧编解码与数据模型
│       ├── transport/           # USB / AWDL / LAN / BLE 自动回退客户端
│       ├── ui/                  # 4×3 键盘区、Force Touch 触控板、设置与扫码面板
│       └── utils/               # 4×3 Bento 碰撞布局引擎 & 光标加速度曲线
├── assets/icon/                 # App 图标与双配色硬件材质设计资产
├── docs/DESIGN.md               # 详细架构与协议设计文档
└── AGENTS.md                    # 给 AI Agent 修改快捷键的操作指南
```

---

## 未来计划（Roadmap）

仓库底层已预留跨平台协议与抽象，后续计划在主力 macOS + iOS 稳定演进之余按需扩展：
- **Windows 10/11 电脑端完善**：统一成品打包、音频输入枚举与跨平台自动化安装体验；
- **Android 手机端完善**：补齐原生离线/流式语音识别、免手动脚本的 USB 自动隧道与正式签名分发。

---

## 开源协议

本项目基于 [MIT License](LICENSE) 开源。
