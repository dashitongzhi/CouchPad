# CouchPad

轻量级、超低延迟、**零公网中转**的「手机遥控电脑」系统（躺姿单手 MacBook 控制台）。

- **电脑端（Rust + macOS Swift AWDL Bridge）**：原生 Quartz `CGEvent` / Win32 `SendInput` 键鼠注入、Carbon 输入法自动识别语音输入（豆包 `Fn` / 微信 `Ctrl` / Chatterfly `⌥` / Apple 拼音 `F5`）、`config.yaml` 热重载（250ms 实时同步手机）、HMAC-SHA256 鉴权。
- **手机端（Flutter: iOS / Android）**：
  - **双硬件外观一键切换**：**深空黑（Space Black）** 与 **经典银（Classic Silver）** MacBook Pro 阳极氧化铝机身 + 黑色 Magic Keyboard 剪刀脚键帽 + 全屏无边框 Force Touch 玻璃触控板；
  - **4×3 俄罗斯方块自由编排键盘**：支持 `1×1` ~ `4×3` 任意矩形形态、拖动移位/互换、四向智能缩放（严格防重叠），所有按钮由电脑端 `config.yaml` 动态下发；
  - **可拖拽比例拉手条**：上下自由调节键盘区与触控板比例（30%–72%），双击复位并持久化；
  - **完整 13 项 Mac 触控板手势 + 防单手误触（Palm Rejection）**：单指移动/0ms 左键/双击/拖拽、双指右键/惯性滚轮/捏合缩放、三指查词/调度中心/应用窗口/切桌面、四指显示桌面/聚焦搜索，全部分级触感反馈；
  - **已记住设备自动直连**：配对一次即可免扫码自动重连，支持自定义电脑名称。
- **无中转多通道（自动优先级：`USB > AWDL > LAN`）**：
  - **USB 插线（`< 1ms`，绕开 AP 隔离，免 MFi）**：iOS 走 `usbmuxd` 自动打通 `127.0.0.1:19421`；Android 见 `desktop/scripts/android-usb.sh`；
  - **AWDL 类 AirDrop 纯无线（`2–5ms`，绕开 AP 隔离）**：iPhone ↔ Mac 走 `Network.framework` (`includePeerToPeer = true`)，拔线直连且不影响 Wi-Fi 上网；
  - **LAN TCP + mDNS（`2–8ms`）**：支持局域网与 Tailscale 直连。

---

## 快速启动

### 1. 编译并启动电脑端守护进程（macOS）

```bash
cd desktop
swiftc -O crates/couchpad-transport/swift/awdl_bridge.swift -o target/release/couchpad-awdl-bridge
cargo build --release --bin couchpad-daemon
./target/release/couchpad-daemon
```

首次启动会自动生成 `desktop/config.yaml`（含 64 位随机预共享 Token）、检测 macOS 辅助功能权限并打印配对二维码。

### 2. 构建并安装手机端（iOS 真机原地覆盖不丢配对数据）

```bash
cd mobile
flutter pub get
flutter build ios --release
xcrun devicectl device install app --device <YOUR_IPHONE_UDID> build/ios/iphoneos/Runner.app
```

---

## 自定义快捷键与 Agent 配置

编辑 `desktop/config.yaml` 保存即可在 250ms 内热同步到手机；如需让 AI Agent 自动帮你增删改快捷键，详见 [AGENTS.md](AGENTS.md) 与架构设计文档 [docs/DESIGN.md](docs/DESIGN.md)。
