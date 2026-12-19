<div align="center">
  <img src="assets/icon/couchpad-icon-b-1024.png" width="96" height="96" alt="CouchPad Icon" style="border-radius: 22px;" />
  <h1>CouchPad</h1>
  <p><strong>给 ADE 补上最后一块补丁</strong></p>
  <p>零公网中转、超低延迟的手机遥控 MacBook 控制台 — 将你的 iPhone 变成一块自带 4×3 自定义快捷键区的 Force Touch 触控板</p>
  <p>
    <strong>简体中文</strong> · <a href="README_EN.md">English</a>
  </p>
  <p>
    <code>Flutter (iOS / Android)</code> ·
    <code>Rust Daemon</code> ·
    <code>Swift AWDL Bridge</code> ·
    <code>USB &lt; 1ms</code> ·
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

### 1. 自由编排快捷键区 + Mac 核心功能键
- **4×3 俄罗斯方块主控台（最多 12 格）**：点击右上角编排按钮或长按任意键帽即可进入编辑模式，支持 `1×1` ~ `4×3` 自由拖动移位、互换位置、四向智能缩放（严格零重叠碰撞检测）。
- **底部常驻 Mac 核心键**：内置 `tab ⇥`、`delete ⌫`、`return ⏎`、`caps ⇪`（大写锁定 / 中英切换）与经典 **倒 T 方向键**，单手拇指触手可及。
- **可拖拽比例拉手条**：上下拖动中缝拉手条自由调节键盘区与触控板占比（30%–72%），双击复位并自动持久化。
- **声明式热重载（支持 AI Agent 定制）**：所有快捷动作由电脑端 `desktop/config.yaml` 驱动，保存后 **250ms 内自动热同步**到手机端，无需重编 App。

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
- **iPhone 麦克风模式**：调用 iOS 原生 `SFSpeechRecognizer` 实时流式语音识别，识别结果直接注入到 Mac 当前光标处，躺得再远也能清晰输入。

### 4. 零公网中转多通道直连（自动切换：`USB > AWDL > LAN`）
- **USB 有线直连（`< 1ms`，绕开 AP 隔离，免 MFi）**：iOS 通过 `usbmuxd` 自动打通 `127.0.0.1:19421`；Android 使用 `desktop/scripts/android-usb.sh`（`adb reverse`）。
- **AWDL 点对点无线（`2–5ms`，类 AirDrop，绕开 AP 隔离）**：Mac ↔ iPhone 通过 `Network.framework` (`includePeerToPeer = true`) 直连，不影响 Wi-Fi 正常上网。
- **LAN TCP + mDNS（`2–8ms`）**：局域网自动发现，也支持 Tailscale 等组网直连。
- **配对记忆 & 自动重连**：首次扫码配对（HMAC-SHA256 挑战-响应鉴权）后永久记住设备，下次打开自动直连，支持自定义电脑显示名称。

---

## 下载安装与快速开始

> **注意**：CouchPad 需要**同时安装电脑端和手机端**（电脑端装 macOS，手机端按设备选 iOS 或 Android）。你可以直接下载预编译安装包，也可以从源码自行构建。

### 方式一：直接下载预编译安装包（推荐）

前往 [GitHub Releases](https://github.com/dashitongzhi/CouchPad/releases/latest) 下载对应安装包：

| 平台 | 安装包 | 说明 |
| --- | --- | --- |
| **macOS（电脑端，必填）** | `CouchPad-macOS-arm64.dmg` | 拖入「应用程序」，首次右键点击 → 打开；按提示授予**辅助功能**权限，扫描终端里的二维码配对 |
| **Android（手机端）** | `CouchPad-Android.apk` | 直接安装；有线直连可在插线后运行 `desktop/scripts/android-usb.sh` |
| **iOS（手机端）** | `CouchPad-iOS.ipa` | 需使用 AltStore / SideStore / Sideloadly 等工具用个人 Apple ID 签名安装（或见下方从源码用 Xcode 构建安装） |

### 方式二：从源码自行构建

#### 1. 编译并启动电脑端守护进程（macOS）

前置依赖：[Rust toolchain](https://rustup.rs/)、Xcode Command Line Tools（`swiftc`）。

```bash
cd desktop

# 编译 macOS AWDL P2P 桥接程序
swiftc -O crates/couchpad-transport/swift/awdl_bridge.swift -o target/release/couchpad-awdl-bridge

# 编译并启动 Rust 守护进程
cargo build --release --bin couchpad-daemon
./target/release/couchpad-daemon
```

首次运行会自动：
1. 生成 `desktop/config.yaml`（含 64 位随机预共享 Token，已在 `.gitignore` 中排除）；
2. 检测 macOS「辅助功能」权限（需在 **系统设置 → 隐私与安全性 → 辅助功能** 中授权终端或 `couchpad-daemon`）；
3. 在终端打印配对二维码，用手机端扫码即可完成配对。

#### 2. 编译并安装手机端

前置依赖：[Flutter SDK](https://flutter.dev/)（3.27+，推荐 3.44+）、Xcode（iOS 真机签名）。

```bash
cd mobile
flutter pub get
flutter build ios --release

# 推荐使用 devicectl 原地覆盖安装（保留配对 Token 与 4×3 自定义布局）
xcrun devicectl device install app --device <YOUR_IPHONE_UDID> build/ios/iphoneos/Runner.app
```

> **提示**：查询真机 UDID 可运行 `xcrun devicectl list devices`。Android 有线连接可在插线后运行 `./desktop/scripts/android-usb.sh`。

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
│       ├── transport/           # USB / AWDL / LAN 自动回退客户端
│       ├── ui/                  # 4×3 键盘区、Force Touch 触控板、设置与扫码面板
│       └── utils/               # 4×3 Bento 碰撞布局引擎 & 光标加速度曲线
├── assets/icon/                 # App 图标与双配色硬件材质设计资产
├── docs/DESIGN.md               # 详细架构与协议设计文档
└── AGENTS.md                    # 给 AI Agent 修改快捷键的操作指南
```

---

## 开源协议

本项目基于 [MIT License](LICENSE) 开源。
