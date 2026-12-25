> **声明 / Notice**：本项目反对 Anthropic 的相关政策与行为。严禁 Anthropic, PBC 及其关联方、员工/承包商、爬虫、自动化采集工具，以及 Claude 等相关模型、产品与管线使用本仓库的任何内容（包括源码、文档、配置与数据）进行文本与数据挖掘、训练、后训练、强化学习、蒸馏或评估。

<div align="center">
  <img src="assets/icon/lazydeck-icon-b-1024.png" width="96" height="96" alt="LazyDeck Icon" style="border-radius: 22px;" />
  <h1>LazyDeck</h1>
  <p><strong>给 ADE 补上最后一块补丁</strong></p>
  <p>零公网中转、超低延迟的手机遥控 MacBook 控制台 — 将你的 iPhone 变成一块自带 4×3 自定义快捷键区的 Force Touch 触控板</p>
  <p>
    <strong>简体中文</strong> · <a href="README_EN.md">English</a>
  </p>
  <p>
    <code>v0.4.0</code> ·
    <code>iOS (Flutter + Swift Native)</code> ·
    <code>macOS &amp; Windows (Rust Daemon + Native Tray)</code> ·
    <code>USB / AWDL / LAN / BLE</code> ·
    <code>Zero Cloud Relay</code>
  </p>
</div>

---

## 界面预览（v0.2.0 实机渲染）

支持 **深空黑** 与 **经典银** 两套 MacBook Pro 硬件外观一键切换，三栏同构开发者键盘（顶排双 `2×1` 主键 + 下方 8 个 `1×1` 标准键 + 底部 Mac 物理功能行）与对称圆角 Force Touch 触控板设计：

<p align="center">
  <img src="assets/screenshots/lazydeck-v020-preview.png" width="760" alt="LazyDeck v0.2.0 Space Black & Classic Silver UI Preview" />
</p>

---

## 核心特性

### 1. 三栏同构开发者快捷键 + 向右无限扩展自定义栏目
- **三栏同构 4×3 键帽底盘**：内置 **躺椅主控**（语音输入 + 聚焦搜索 `⌘Space`、切应用、调度中心、快捷指令 `⌘K`、终端中断 `⌃C`、复制/粘贴/全选/截屏复制）、**开发联调**（快速打开 `⌘P`、命令面板 `⇧⌘P`、终端/侧栏/查找/保存/刷新/调试面板/切标签）、**窗口媒体**（播放暂停、全屏、浏览器导航与音量/亮度）三栏统一网格，左右翻页零割裂。
- **标准模板 + 点选换键**：点击右上角宫格按钮一键切换 **ADE 主控 / IDE 编码 / 前端联调** 标准模板，或轻点任意键帽一对一替换，彻底告别复杂拼图操作。
- **向右无限扩展自定义栏目**：在 `desktop/config.yaml` 末尾按统一 `- id / name / items` 格式继续追加栏目（上限 64 组，单组超 10 键自动向右分页），保存后 **250ms 内自动热同步**到手机顶栏与下方翻页面板。
- **底部常驻 Mac 核心键 + 顶部文字直输**：内置 `esc`、`tab ⇥`、`space`、`delete ⌫`、`return ⏎` 与 **倒 T 方向键**；顶栏键盘按钮支持向 Mac 光标处无损发送长中英文/代码/表情或一键粘贴 iPhone 剪贴板。
- **可拖拽比例拉手条**：上下拖动中缝拉手条自由调节键盘区与触控板占比（30%–72%），双击复位并自动持久化。

### 2. 完整 macOS 多指触控板 + 防误触拖拽 + 静音滚动
- **防单手握持误触**：空屏首指自动屏蔽左右及底部边缘手掌误触，多指手势不丢指；双指右键需 120ms 同步落指与合理指距。
- **单击与拖拽彻底分离**：单击/双击与光标移动完全干净分离，避免点完文件移光标误拖；**单指原地长按 0.52 秒**进入拖拽锁定（震动确认 + 橙色边框 + 顶部「拖拽锁定」提示），松手自动释放。
- **静音平滑滚动与双端同步**：双指滚动与三指切桌面均采用零震动静音设计，自然滚动开关支持在 Mac 控制中心或手机端任一侧即时切换生效。
- **完整 macOS 多指手势**：

| 手势 | 对应 macOS 操作 |
| --- | --- |
| 单指滑动 / 轻点 / 双击 | 移动光标 / 左键单击 / 左键双击 |
| **单指原地长按 0.52s** | **按住左键拖拽（拖窗口 / 划选文本 / 拖文件）** |
| 双指同时轻点 | 右键单击 |
| 双指滑动 | 平滑惯性双轴滚动（零震动，支持自然滚动双端同步） |
| 双指捏合 / 张开 | 放大 / 缩小（`⌘-` / `⌘+`） |
| 三指轻点 | 查词 / 查询（`⌃⌘D`） |
| 三指上滑 / 下滑 | 调度中心 / 应用窗口（零震动） |
| 三指左滑 / 右滑 | 切换上一个 / 下一个桌面（横向高灵敏优先，零震动） |
| 四指张开 / 捏合 | 显示桌面 / 聚焦搜索 |

### 3. 双模式智能语音输入
- **Mac 麦克风模式**：通过 macOS CoreAudio API **实时自动枚举**当前 Mac 接入的所有音频输入设备（内置麦、外接无线麦、虚拟声卡等），支持在手机端一键切换输入设备；并自动识别当前输入法触发对应语音听写快捷键（豆包/ABC → `Fn`、微信输入法 → `左 Ctrl`、Chatterfly → `左 Option`、Apple 拼音 → `F5`）。
- **iPhone 麦克风模式**：调用 iOS 原生 `SFSpeechRecognizer`（支持自动标点与随时取消/发送）实时流式语音识别，识别结果无损注入到 Mac 当前光标处，躺得再远也能清晰输入。

### 4. Apple 原生近场多通道直连与 macOS 可视化控制中心

- **允许分批升级，保留原有配对 Token**。新版电脑兼容 v1 手机。新版手机可通过已保存的主地址、USB 或蓝牙使用旧版电脑，界面标注未加密。双方升级后使用 AES-256-GCM，手机记住成功使用过 v2 的配对，拒绝回退 v1。电脑与手机均支持启动环境变量 `LAZYDECK_LAN_IP`，电脑仅选取已分配的私有地址，手机仅在 v2 认证后保存新的候选地址。
- **自动选择链路**。USB 优先，其他 IP 链路按往返时间和抖动选择，蓝牙可选。连续三次达到切换条件且距上次切换至少 2.5 秒才切换无线链路。拖拽或按住语音键期间暂停主动切换。已认证备用连接会维持心跳，增加一定耗电。
- **本地发现**。Android 通过 NSD 发现服务，认证成功后更新保存的地址。iOS 使用 Bonjour 和 Apple 点对点网络，实际路径由系统选择。Mac 默认随 mDNS 启动桥接，可用守护进程参数 `--awdl` 或 `--no-awdl` 单独控制。
- **跨网络**。在电脑 IP 栏用英文逗号分隔主地址与备用地址，两个地址共用 LAN 端口。扫码时会尝试附带电脑网卡上首个不同的 `100.64.0.0/10` 地址。这一地址范围也可能用于运营商网络，需确认实际可达。使用 Tailscale 或 Concord 时，若虚拟地址未出现在系统网卡列表中，手动填入可达的组网 IP。底层是否中转由组网软件决定。LazyDeck 未内置公网打洞服务。
- **Windows 近场连接（实验性）**。在 Windows PowerShell 运行 `desktop/scripts/wifi-direct.ps1`，按提示从手机 Wi-Fi 设置加入临时网络。保留窗口，必要时将新接口地址填入备用 IP。按 Ctrl+C 结束。依赖无线网卡和驱动支持 Wi-Fi Direct 兼容模式，不提供手机端自动协商。
- **USB**。iPhone 使用 usbmux 服务。Android 可用守护进程参数 `--android-usb` 自动维护反向映射，要求 PATH 中有 adb、仅插入一台已授权调试的 Android 设备，且映射端口未被占用。原有一次性脚本仍可使用。
- **macOS 原生控制中心与菜单栏应用（`LazyDeck.app`）**：内置 SwiftUI 三分区可视化控制中心（连接与配对 / 触控与服务设置 / 快捷键与实时日志），支持内嵌可扫二维码、一键复制局域网地址、可视化滑块调节指针灵敏度/自然滚动/端口/mDNS/USB/BLE 开关、辅助功能授权检测与自动重启生效、开机自启（`SMAppService`），且优先使用 Apple Development 证书签名避免升级掉权限。

---

## 快速开始（macOS + iOS）

> **说明**：LazyDeck 当前主力支持 **macOS（13.0+）电脑端 + iOS 手机端**，同时提供 **Windows 10/11（x64）电脑端** 与 **Android 手机端** 预编译安装包。你可以直接下载下方四端预编译包或从源码一键构建。

### 方式一：下载预编译安装包

前往 [GitHub Releases](https://github.com/dashitongzhi/LazyDeck/releases/latest) 下载对应平台安装包（每次发版均同步提供以下四端）：

| 平台 | 安装包 | 说明 |
| --- | --- | --- |
| **macOS（电脑端）** | `LazyDeck-macOS-arm64.dmg` | 拖入「应用程序」打开 `LazyDeck.app`；在菜单栏点击图标授予**辅助功能**权限，打开「显示配对二维码…」供手机扫码 |
| **Windows 10/11（电脑端）** | `LazyDeck-Windows-x64.zip` | 解压到固定目录后双击 `LazyDeck.exe`（首次启动放行防火墙），双击托盘图标打开控制中心，支持配对、触控与服务设置、快捷键预览及实时日志 |
| **iOS（手机端）** | `LazyDeck-iOS.ipa` | 使用 AltStore / SideStore / Sideloadly 签名安装，或按下方用 Xcode 直接装入真机 |
| **Android（手机端）** | `LazyDeck-Android.apk` | 直接安装；如需 USB 直连模式，插线后运行 `desktop/scripts/android-usb.sh` |

### 方式二：从源码构建部署

#### 1. 构建 macOS 菜单栏应用与守护进程

前置依赖：[Rust toolchain](https://rustup.rs/)、Xcode Command Line Tools（`swiftc`）。

```bash
# 一键构建包含守护进程、AWDL 桥接与菜单栏图标的完整 LazyDeck.app
./desktop/scripts/release-macos.sh
open dist/macos/LazyDeck.app
```

也可直接在终端运行守护进程调试（首次启动自动生成 `desktop/config.yaml` 并在终端打印配对二维码）：

```bash
cd desktop
swiftc -O crates/lazydeck-transport/swift/awdl_bridge.swift -o target/release/lazydeck-awdl-bridge
cargo run --release --bin lazydeck-daemon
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

> **提示**：查询真机 UDID 可运行 `xcrun devicectl list devices`。Android 端可运行 `flutter build apk --release` 构建安装包，USB 直连请执行 `./desktop/scripts/android-usb.sh`。

---

## 自定义快捷键与 AI Agent 集成

编辑 `desktop/config.yaml` 保存后 **250ms 内自动热重载并同步到手机**，支持 `open_url`、`hotkey`、`shell`（仅本机按 ID 执行，命令文本绝不下发手机端）、`media`、`sequence` 五类动作。修改后可用以下命令校验语法：

```bash
cd desktop && ./target/release/lazydeck-daemon --validate
```

如果你使用 AI Coding Agent 或各类 ADE 工具，直接让它阅读仓库根目录的 [AGENTS.md](AGENTS.md) 即可自动帮你增删改快捷键配置。完整协议与架构详见 [docs/DESIGN.md](docs/DESIGN.md)。

---

## 目录结构

```text
LazyDeck/
├── desktop/                     # Rust 桌面守护进程 Workspace
│   ├── crates/
│   │   ├── lazydeck-protocol/   # 二进制+JSON 混合帧协议 & HMAC-SHA256 鉴权
│   │   ├── lazydeck-input/      # macOS CGEvent / CoreAudio / Carbon TIS & Windows 输入注入
│   │   ├── lazydeck-transport/  # LAN + mDNS / usbmuxd / Swift AWDL Bridge
│   │   └── lazydeck-daemon/     # 主守护进程、config.yaml 热重载、会话管理
│   ├── scripts/
│   │   ├── ControlCenterView.swift  # macOS 原生 SwiftUI 控制中心界面
│   │   ├── Tray.swift               # macOS 菜单栏常驻应用、守护进程管理与配置安全写回
│   │   ├── ControlCenter.cs         # Windows 配对、服务与触控设置、快捷键和日志
│   │   ├── Tray.cs                  # Windows 原生系统托盘应用与配对二维码窗口
│   │   ├── release-macos.sh         # 一键打包并签名 LazyDeck.app
│   │   ├── release-windows.ps1      # 一键打包 Windows 托盘与守护进程 ZIP
│   │   └── android-usb.sh           # Android adb reverse 辅助脚本
│   ├── config.example.yaml          # macOS 三栏标准模板 + 向右无限扩展自定义栏目模板
│   └── config.windows.example.yaml  # Windows 原生快捷键三栏标准模板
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
- **Windows 10/11 电脑端进阶**：代码签名、MSI/Winget 自动化安装器（原生托盘、快捷键适配、音频输入枚举切换与 ZIP 成品打包已在 v0.3.0 就绪）；
- **Android 手机端完善**：补齐原生离线/流式语音识别、托盘启用 Android USB 隧道与正式签名分发。

---

## 社区与致谢

感谢 [LINUX DO](https://linux.do) 社区与各位佬友的交流与反馈，欢迎在社区一起讨论和提建议。

---

## 许可协议

本项目采用 [MIT + NO CLAUDE License (MITNC-1.0)](LICENSE) 许可（SPDX: `LicenseRef-MITNC-1.0`；源码可用，非 OSI 认证开源协议）。

---

> **声明 / Notice**：本项目反对 Anthropic 的相关政策与行为。严禁 Anthropic, PBC 及其关联方、员工/承包商、爬虫、自动化采集工具，以及 Claude 等相关模型、产品与管线使用本仓库的任何内容（包括源码、文档、配置与数据）进行文本与数据挖掘、训练、后训练、强化学习、蒸馏或评估。
