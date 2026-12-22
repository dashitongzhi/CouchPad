# LazyDeck 详细技术与实施方案

> **定位**：面向开发者的轻量级、超低延迟、**零公网中转**「手机遥控电脑」系统（躺姿单手操作），采用 **Rust 电脑端守护进程 + Flutter 跨端移动 App**，原生支持 **LAN 直连 / USB 插线 / AWDL 类 AirDrop / BLE 蓝牙** 四大本地与近场通道，彻底绕开路由器 AP 隔离。

---

## 1. 核心设计目标与约束

1. **零公网中转**：不依赖任何外部 VPS、云中转或 VPN 槽位（避免与手机端 sing-box 等代理冲突）。
2. **原生绕开 AP 隔离**：
   - iPhone ↔ Mac：无线走 **AWDL（`Network.framework` `includePeerToPeer`）**，插线走 **USB（`usbmuxd`）**。
   - iOS / Android ↔ macOS / Windows 11：无线走 **BLE GATT**，插线走 **USB（`usbmuxd` / `adb`）**；无 AP 隔离或有内网互通时自动支持 **LAN TCP**。
3. **竖屏单手 3:2 布局**：
   - **上 3/5（60%）**：配置驱动的开发者快捷键面板，由电脑端 `config.yaml` 动态下发并热重载。
   - **下 2/5（40%）**：相对位移触控板（严禁绝对坐标映射），自研底层多指状态机 + 指针加速度曲线 + 16ms 帧合并。
4. **最小权限与安全边界**：
   - macOS 端仅需「辅助功能（Accessibility）」权限，启动时调用 `AXIsProcessTrusted` 自动检测；不申请「屏幕录制」或「输入监控」。
   - 所有通道强制预共享 Token 鉴权；`shell` 动作仅允许按 `action_id` 触发电脑端预定义命令，绝不接收手机端传入的任意命令字符串。

---

## 2. 总体架构

```mermaid
flowchart TB
    subgraph Mobile["手机端：Flutter App (iOS / Android)"]
        UI_Top["上 3/5：动态快捷键面板\n(分组网格 / 触感反馈)"]
        UI_Bot["下 2/5：相对位移触控板\n(Listener 手势状态机 + 16ms 合并)"]
        M_Proto["统一帧协议编解码器 (Binary + JSON)"]
        M_Trans["Transport 抽象层"]
        M_LAN["LAN TCP Client"]
        M_USB["USB Local TCP Server\n(127.0.0.1:19421)"]
        M_AWDL["AWDL Swift Plugin\n(NWBrowser/NWConnection)"]
        M_BLE["BLE Peripheral Plugin\n(GATT Server)"]

        UI_Top --> M_Proto
        UI_Bot --> M_Proto
        M_Proto --> M_Trans
        M_Trans --> M_LAN
        M_Trans --> M_USB
        M_Trans --> M_AWDL
        M_Trans --> M_BLE
    end

    subgraph Desktop["电脑端：Rust Daemon (macOS / Windows 11)"]
        D_LAN["LAN TCP Listener + mDNS"]
        D_USB["usbmuxd Client (iOS)\n/ adb Bridge (Android)"]
        D_AWDL["AWDL Swift Bridge\n(NWListener includePeerToPeer)"]
        D_BLE["BLE Central (btleplug)"]
        D_Trans["统一 Transport Manager\n(鉴权 / 心跳 / 多连接管理)"]
        D_Proto["统一帧协议解码器"]
        D_Input["OS 键鼠注入层\nmacOS: Quartz CGEvent\nWin11: Win32 SendInput"]
        D_Action["动作执行引擎\n(open_url / hotkey / shell / media)"]
        D_Cfg["config.yaml + notify 热重载"]

        D_LAN --> D_Trans
        D_USB --> D_Trans
        D_AWDL --> D_Trans
        D_BLE --> D_Trans
        D_Trans --> D_Proto
        D_Proto --> D_Input
        D_Proto --> D_Action
        D_Cfg --> D_Action
        D_Cfg -- "CONFIG_SYNC" --> D_Trans
    end

    M_LAN <-->|"TCP :19420"| D_LAN
    M_USB <-->|"USB 数据线 (usbmuxd)"| D_USB
    M_AWDL <-->|"P2P Wi-Fi (AWDL)"| D_AWDL
    M_BLE <-->|"BLE GATT (WriteNoResp / Notify)"| D_BLE
```

---

## 3. Monorepo 目录结构

```text
/Users/kral/project/LazyDeck/
├── README.md
├── .gitignore
├── docs/
│   └── DESIGN.md                     # 本设计文档
├── desktop/                          # Rust 电脑端 (Cargo Workspace)
│   ├── Cargo.toml
│   ├── config.example.yaml           # 示例配置文件（预置常用开发动作）
│   └── crates/
│       ├── lazydeck-protocol/        # 协议帧定义、编解码、HMAC 鉴权（纯逻辑，零 OS 依赖）
│       │   └── src/
│       │       ├── lib.rs
│       │       ├── frame.rs          # 二进制帧头 + 紧凑鼠标帧 + JSON 控制帧
│       │       └── auth.rs           # Token / Challenge-Response 校验
│       ├── lazydeck-input/           # 跨平台键鼠注入与权限检测
│       │   └── src/
│       │       ├── lib.rs            # 统一 InputBackend trait
│       │       ├── macos.rs          # Quartz CGEvent + AXIsProcessTrusted
│       │       └── windows.rs        # Win32 SendInput + 虚拟键/扫描码映射
│       ├── lazydeck-transport/       # 四大无中转传输通道实现
│       │   ├── src/
│       │   │   ├── lib.rs            # TransportConnection 统一抽象
│       │   │   ├── lan.rs            # TCP Listener + mDNS (_lazydeck._tcp)
│       │   │   ├── usbmux.rs         # macOS Unix Socket / Win11 127.0.0.1:27015 plist 协议
│       │   │   ├── awdl.rs           # macOS AWDL 桥接层 (Phase 2)
│       │   │   └── ble.rs            # btleplug Central 客户端 (Phase 3)
│       │   └── swift/                # macOS NWListener (includePeerToPeer=true) 薄封装 (Phase 2)
│       └── lazydeck-daemon/          # 主程序入口：CLI、配置热重载、动作引擎、二维码打印
│           └── src/
│               ├── main.rs
│               ├── config.rs         # YAML Schema、校验、notify 热重载
│               ├── actions.rs        # open_url / hotkey / shell / media 执行器
│               └── session.rs        # 单会话状态机、心跳超时、配置同步
└── mobile/                           # Flutter 手机端 (iOS 优先，兼容 Android)
    ├── pubspec.yaml
    ├── lib/
    │   ├── main.dart
    │   ├── app/
    │   │   ├── theme.dart            # 深色 OLED 语义色板与排版 Token
    │   │   └── state.dart            # 连接状态、配置模型、灵敏度设置
    │   ├── protocol/
    │   │   ├── frame.dart            # 与 Rust 1:1 对齐的二进制/JSON 帧编解码
    │   │   └── models.dart           # ActionItem, ActionGroup, ServerConfig
    │   ├── transport/
    │   │   ├── transport.dart        # 抽象接口 + 自动重连 + 通道切换
    │   │   ├── lan_transport.dart    # TCP Socket 客户端
    │   │   ├── usb_transport.dart    # 本地 TCP Server (127.0.0.1:19421) 等待 usbmuxd 连入
    │   │   ├── awdl_transport.dart   # MethodChannel/EventChannel 桥接 iOS AWDL (Phase 2)
    │   │   └── ble_transport.dart    # BLE Peripheral GATT 通道 (Phase 3)
    │   ├── ui/
    │   │   ├── remote_page.dart      # 主遥控页（严格 3:2 竖屏布局 + 安全区）
    │   │   ├── status_bar.dart       # 顶部 36px 通道/延迟/配对状态条
    │   │   ├── deck_panel.dart       # 上 3/5 快捷键分组面板与触觉按钮卡片
    │   │   ├── touchpad_panel.dart   # 下 2/5 触控板视图 + 底层 Listener 手势状态机
    │   │   └── connect_sheet.dart    # 配对/扫码/手动 IP/通道选择底部面板
    │   └── utils/
    │       └── accel.dart            # 指针加速度曲线与 16ms 帧累加器
    ├── ios/                          # Info.plist 权限声明 + Swift AWDL/BLE 原生插件
    └── android/                      # Android 权限与后续适配
```

---

## 4. 技术栈与核心依赖选型

### 4.1 电脑端（Rust 1.100.1）

| 模块 | 选型 Crate | 选择理由与避坑说明 |
| :--- | :--- | :--- |
| 异步运行时 | `tokio` (`full`) | 统一管理 TCP、Unix Socket、定时心跳、子进程与文件监听 |
| 配置与热重载 | `serde` + `serde_yaml` + `notify` | 解析 `config.yaml`，配合 200ms debounce 热重载，校验失败保留旧配置不崩溃 |
| 鉴权与加密 | `hmac` + `sha2` + `rand` | 挑战-响应 Token 校验，避免明文 Token 裸传 |
| 局域网发现 | `mdns-sd` | 纯 Rust 跨平台 mDNS，广播 `_lazydeck._tcp.local.` |
| USB 直连 | `plist` + `tokio::net::UnixStream` / `TcpStream` | 直连系统 `usbmuxd`，零第三方 C 库依赖，无需 MFi |
| macOS 键鼠注入 | `core-graphics` + `core-foundation` + `objc2` / `libc` FFI | **不盲用 `enigo`**：直接调用 `CGEventCreateMouseEvent`、`CGEventCreateScrollWheelEvent(Pixel)` 及 `AXIsProcessTrusted()`，解决拖拽丢事件、多屏偏移与滚轮卡顿 |
| Windows 键鼠注入 | `windows-sys` (`Win32_UI_Input_KeyboardAndMouse`) | 直调 Win32 `SendInput`，相对位移（`MOUSEEVENTF_MOVE`）与扫描码组合键最稳 |
| 打开网页 | `open` | 跨 macOS (`open`) / Windows (`ShellExecuteW`) 调用默认浏览器 |
| 配对二维码 | `qrcode` | 启动时在终端直接输出配对二维码（内含 Token + LAN IP + Port） |
| BLE 蓝牙 (Phase 3) | `btleplug` | 跨 macOS/Windows 最成熟的 Rust BLE **Central** 库 |
| 日志 | `tracing` + `tracing-subscriber` | 结构化调试日志，排查手势与通道问题清晰 |

### 4.2 手机端（Flutter 3.44.8 / Dart 3.12.2）

| 模块 | 选型 Package | 选择理由 |
| :--- | :--- | :--- |
| 防息屏 | `wakelock_plus` | 躺姿操作保持屏幕常亮（底层调 iOS `isIdleTimerDisabled = true`） |
| 图标 | `lucide_icons_flutter` | 统一、克制的线性开发图标，支持按 `config.yaml` 字符串名映射 |
| 本地持久化 | `shared_preferences` | 保存上次连接的主机信息、Token、触控板灵敏度、自然滚动开关 |
| 扫码配对 | `mobile_scanner` | 扫描电脑端终端打印的配对二维码，一键填入 Token 与地址 |
| 原生触感 | Flutter 内置 `HapticFeedback` | `lightImpact`（按键/轻点）、`mediumImpact`（拖拽锁定）、`selectionClick`（分组切换） |
| 状态管理 | Flutter 内置 `ChangeNotifier` / `ValueNotifier` | 逻辑清晰轻量，触控板高频事件不触发整树 Widget 重建 |
| 原生通道桥接 | Swift `MethodChannel` + `EventChannel` | Phase 2 封装 iOS `Network.framework` AWDL；Phase 3 封装 `CoreBluetooth` Peripheral |

---

## 5. 统一通信协议设计（Protocol v1）

为了同时适配 **TCP 流式通道（LAN / USB / AWDL）** 与 **短包通道（BLE GATT）**，设计极简定长帧头 + 紧凑二进制高频包 + JSON 控制包：

### 5.1 帧格式（TCP / AWDL / USB）

```text
+------------+------------------+---------------------------+
| MsgType 1B | PayloadLen 2B LE | Payload (0..65535 bytes)  |
+------------+------------------+---------------------------+
```

- 最大单帧 64KB（足够容纳上百个快捷按钮的 `CONFIG_SYNC`）。
- 鼠标移动帧总长仅 **7 字节**（1B 类型 + 2B 长度 + 2B `dx` + 2B `dy`），零 JSON 序列化/反序列化开销。

### 5.2 消息类型清单

| `MsgType` | 名称 | 方向 | 编码 | Payload 结构与说明 |
| :--- | :--- | :--- | :--- | :--- |
| `0x01` | `AUTH_CHALLENGE` | Desktop → Mobile | JSON | `{"nonce":"<32B hex>","proto":1,"host":"MacBook-Pro","os":"macos"}` |
| `0x02` | `AUTH_RESPONSE` | Mobile → Desktop | JSON | `{"hmac":"HMAC-SHA256(token, nonce)","client":"iPhone"}` |
| `0x03` | `AUTH_RESULT` | Desktop → Mobile | JSON | `{"ok":true}` 或 `{"ok":false,"error":"invalid_token"}`（失败立即断连） |
| `0x04` | `PING` | 双向 | Binary | `timestamp_ms: u64 LE`（8B），用于保活与 UI 实时 RTT 展示 |
| `0x05` | `PONG` | 双向 | Binary | 原样回显 `timestamp_ms: u64 LE`（8B） |
| `0x06` | `CONFIG_SYNC` | Desktop → Mobile | JSON | 仅下发前端渲染所需的分组与按钮元数据（**剔除 `shell` 命令正文**）：<br>`{"version":3,"groups":[{"id":"web","name":"常用网页","items":[{"id":"gh","label":"GitHub","icon":"github","accent":"cyan"}]}]}` |
| `0x10` | `MOUSE_MOVE` | Mobile → Desktop | Binary | `dx: i16 LE` (2B) + `dy: i16 LE` (2B)，高频相对位移 |
| `0x11` | `MOUSE_BUTTON` | Mobile → Desktop | Binary | `button: u8` (0=左, 1=右, 2=中) + `action: u8` (0=Up, 1=Down, 2=Click, 3=DoubleClick) |
| `0x12` | `MOUSE_SCROLL` | Mobile → Desktop | Binary | `dx: i16 LE` (2B) + `dy: i16 LE` (2B)，像素级平滑滚动增量 |
| `0x20` | `ACTION_TRIGGER` | Mobile → Desktop | JSON | `{"id":"gh","req_id":42}` |
| `0x21` | `ACTION_RESULT` | Desktop → Mobile | JSON | `{"req_id":42,"ok":true,"message":""}`（用于手机端轻反馈或报错提示） |
| `0x22` | `KEY_TEXT` | Mobile → Desktop | JSON | `{"text":"..."}`（预留：后续临时发送短文本/粘贴） |

### 5.3 安全鉴权流程

1. 电脑端首次启动若 `config.yaml` 未配置 `auth.token`，自动生成 32 字节随机十六进制 Token 并写入配置文件（或打印到终端供扫码）。
2. 任意通道建立连接后，电脑端立即下发 `0x01 AUTH_CHALLENGE`（含一次性随机 `nonce`），并启动 5 秒超时定时器。
3. 手机端使用预共享 Token 计算 `HMAC-SHA256(token, nonce)` 回复 `0x02 AUTH_RESPONSE`。
4. 电脑端恒定时间比对（防时序攻击）；通过后回复 `0x03 AUTH_RESULT(ok=true)` 并立刻推送 `0x06 CONFIG_SYNC`。未鉴权前丢弃一切输入/动作报文。

---

## 6. 四大「无中转」传输通道设计

| 通道 | 绕开 AP 隔离 | 适用平台 | 设计预估延迟 | 落地阶段 |
| :--- | :--- | :--- | :--- | :--- |
| **1. LAN TCP + mDNS** | 否（支持普通局域网 & Tailscale/WG） | 全平台 | 2–8 ms | **Phase 1** |
| **2. USB 插线 (`usbmuxd`)** | **是** | iOS ↔ Mac/Win11（Android 走 `adb`） | **< 1 ms** | **Phase 1** |
| **3. AWDL (类 AirDrop)** | **是** | iPhone ↔ Mac | **2–5 ms** | **Phase 2** |
| **4. BLE GATT 蓝牙** | **是** | 全平台（iOS/Android ↔ Mac/Win11） | 15–30 ms | **Phase 3** |

### 6.1 通道 1：LAN TCP 直连
- Rust 监听 `0.0.0.0:19420`（端口可配），同时通过 `mdns-sd` 广播 `_lazydeck._tcp.local.`。
- Flutter 端支持：扫码配对、手动输入 IP:Port（含 Tailscale `100.x.x.x`）、iOS 使用 Bonjour 自动尝试附近服务。已配对的电脑可从记忆列表切换。
- 所有 TCP Socket 强制设置 `TCP_NODELAY = true`（关闭 Nagle 算法，杜绝鼠标移动粘包延迟）。

### 6.2 通道 2：USB 插线直连（免 MFi，立即可用）
- **核心原理**：
  1. Flutter iOS App 在本机起一个极轻量的 Dart `ServerSocket.bind(InternetAddress.loopbackIPv4, 19421)`（无需任何特殊权限或 MFi 证书）。
  2. 电脑端 Rust 后台常驻一个 `usbmuxd` 监听任务：
     - macOS 连接 Unix Socket `/var/run/usbmuxd`
     - Windows 11 连接 TCP `127.0.0.1:27015`（需装有 Apple Mobile Device Support / iTunes 驱动）
  3. Rust 发送 `usbmuxd` plist `Listen` 消息监听设备插拔；检测到 iPhone 接入后，新建一条 `usbmuxd` 连接发送 `Connect(DeviceID, Port=19421.to_be())`。
  4. `usbmuxd` 返回 `Result == 0` 后，该 Socket 自动切换为透明 TCP 字节流直通手机 App 的 `19421` 端口，**直接复用统一帧协议与鉴权流程**。
  5. 若手机 App 尚未打开导致 Connect 拒绝，Rust 按 1.5s 退避重试，打开 App 秒连。

### 6.3 通道 3：AWDL 类 AirDrop 点对点无线（Phase 2）
- **核心原理**：调用 Apple `Network.framework` 并设置 `NWParameters.tcp.includePeerToPeer = true`。允许系统使用点对点链路。最终路径由系统选择，AP 隔离下的可用性和延迟需要实测。
- **iOS 侧（Flutter Swift Plugin）**：
  - `Info.plist` 配置 `NSLocalNetworkUsageDescription` 与 `NSBonjourServices: ["_lazydeck._tcp"]`。
  - `NWBrowser` 扫描 `_lazydeck._tcp` → `NWConnection` 建立 P2P 连接 → 通过 `MethodChannel` 发二进制帧、`EventChannel` 收二进制帧。
- **macOS 侧（Rust + 薄 Swift 静态库/子进程桥接）**：
  - `NWListener` 广播 `_lazydeck._tcp`（`includePeerToPeer = true`），收到字节流直接桥接到 Rust `TransportManager`。

### 6.4 通道 4：BLE GATT 蓝牙（Phase 3）
- **关键架构决策（反向角色）**：
  - **手机端做 Peripheral（GATT Server）** 广播自定义 Service UUID（iOS `CBPeripheralManager` / Android `BluetoothGattServer` 均非常成熟）。
  - **电脑端 Rust 用 `btleplug` 做 Central** 扫描并主动连手机（彻底避开 Rust 跨平台做 BLE Peripheral 支持不完善的大坑）。
- **实际 GATT 传输方向**与手机外设的角色一致。电脑作为中心设备订阅手机的 Notify，接收触控、鉴权响应和快捷键。电脑用 Write Without Response 将挑战、配置和执行结果写入手机。
- 两个方向按 20 字节分片，连续拼接后使用 Protocol v1 的帧头恢复消息边界。UUID 见[桌面连接说明](../desktop/scripts/README.md)。

---

## 7. 电脑端键鼠注入与配置引擎（Rust）

### 7.1 跨平台键鼠注入（避坑细节）

- **macOS（`lazydeck-input/src/macos.rs`）**：
  - **权限自检**：启动时调用 `AXIsProcessTrusted()`。若返回 `false`，终端打印清晰中文引导（`系统设置 → 隐私与安全性 → 辅助功能` 勾选当前终端或 `lazydeck-daemon`），并给出 `open "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"` 快捷打开命令。
  - **相对移动**：获取当前指针全局坐标 `CGEventGetLocation`，计算目标 `(x + dx, y + dy)` 并按所有活跃显示器联合包围盒（`CGGetActiveDisplayList` + `CGDisplayBounds`）做安全钳位，避免多显示器边缘卡死；同时写入 `kCGMouseEventDeltaX` / `kCGMouseEventDeltaY`。
  - **拖拽状态跟踪**：维护 `is_left_down: bool`；按下期间移动自动改发 `kCGEventLeftMouseDragged`（而非 `kCGEventMouseMoved`），确保窗口拖动、文本选中 100% 可靠。
  - **平滑滚轮**：调用 `CGEventCreateScrollWheelEvent2` 并指定 `kCGScrollEventUnitPixel`，手感接近 MacBook 原生触控板。
- **Windows 11（`lazydeck-input/src/windows.rs`）**：
  - 启动时调用 `SetProcessDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2)`。
  - 鼠标移动/点击/滚动全部直调 `SendInput`（`INPUT_MOUSE` + `MOUSEEVENTF_MOVE` / `MOUSEEVENTF_WHEEL` / `MOUSEEVENTF_HWHEEL`）。
  - 快捷键组合直调 `SendInput`（`INPUT_KEYBOARD` + `VK_*` / 扫描码）。

### 7.2 `config.yaml` 配置规范与热重载

```yaml
server:
  lan_port: 19420
  usb_mobile_port: 19421
  enable_mdns: true
  enable_usbmux: true

auth:
  # 留空首次启动自动生成并回写
  token: "replace-with-random-32-byte-hex"

touchpad:
  default_sensitivity: 1.4
  natural_scroll: true

groups:
  - id: web
    name: 常用网页
    items:
      - id: open_github
        label: GitHub
        icon: github
        accent: cyan
        action:
          type: open_url
          url: "https://github.com"

      - id: open_localhost
        label: Local 3000
        icon: globe
        accent: emerald
        action:
          type: open_url
          url: "http://localhost:3000"

  - id: dev
    name: 开发工具
    items:
      - id: switch_app
        label: 切应用
        icon: layers
        accent: amber
        action:
          type: hotkey
          # mod 在 macOS 自动映射为 cmd，Windows 自动映射为 ctrl
          keys: ["mod", "tab"]

      - id: close_tab
        label: 关标签
        icon: x
        accent: rose
        action:
          type: hotkey
          keys: ["mod", "w"]

      - id: open_terminal
        label: 终端项目
        icon: terminal
        accent: violet
        action:
          type: shell
          # 仅在本地执行，不会下发给手机端
          macos: "open -a Terminal ~/project"
          windows: "wt -d %USERPROFILE%\\project"

  - id: media
    name: 系统与媒体
    items:
      - id: play_pause
        label: 播放/暂停
        icon: play
        accent: cyan
        action:
          type: media
          command: play_pause

      - id: vol_up
        label: 音量 +
        icon: volume-2
        accent: slate
        action:
          type: media
          command: volume_up

      - id: vol_down
        label: 音量 -
        icon: volume-1
        accent: slate
        action:
          type: media
          command: volume_down

      - id: mute
        label: 静音
        icon: volume-x
        accent: slate
        action:
          type: media
          command: mute

      - id: lock_screen
        label: 锁屏
        icon: lock
        accent: rose
        action:
          type: media
          command: lock_screen
```

---

## 8. 手机端 UI/UX 与触控板手感设计（Flutter）

### 8.1 视觉语言（OLED 暗夜硬件控制台风格）
- **设计定位**：面向「关灯躺床单手操作」的实用工具美学——克制、低眩光、高对比触控边界，避免花哨渐变或通用 AI 卡片感。
- **语义色板**：
  - `bgCanvas`: `#0A0C10`（接近 OLED 纯黑，省电不刺眼）
  - `bgSurface`: `#141820`（快捷键按钮常态底色）
  - `bgSurfacePressed`: `#1E2430`（按压反馈底色）
  - `bgTouchpad`: `#101319`（触控板微凹哑光面板，配极淡点阵/细边框界定边界）
  - `borderSubtle`: `rgba(255, 255, 255, 0.07)`
  - `accentPrimary`: `#38BDF8`（冷青，用于连接在线、激活分组）
  - `accentWarn` / `accentDanger`: `#F59E0B` / `#F43F5E`（拖拽锁定、重连中、断开状态）
- **安全区与防误触**：
  - 竖屏锁定（`DeviceOrientation.portraitUp`）。
  - 触控区左右留出 `16px` 边距避开 iOS 系统级侧滑返回手势；底部留出 `max(16px, MediaQuery.padding.bottom)` 避开 Home Indicator。

### 8.2 严格 3:2 竖屏分区布局

- **顶部极简状态栏（36px）**：
  - 左侧：连接状态绿点 + 当前通道徽章（`USB` / `AWDL` / `LAN` / `BLE`）+ 实时延迟（如 `1 ms`）。
  - 右侧：设置/配对弹窗入口按钮（切换灵敏度、自然滚动、扫码/切换主机）。
- **上半区（`Expanded(flex: 6)` — 约 60%）**：
  - 顶部分组胶囊栏（支持点击切换或左右 `PageView` 滑动切组）。
  - 下方 3 列网格卡片（大点击热区，单手大拇指易达），每个按钮含 Lucide 图标 + 清晰中文名 + 微妙按压缩放动画（`AnimatedScale` 0.95, 80ms）+ `HapticFeedback.lightImpact()`。
  - 若某组按钮超出当前页，仅在该区域内部支持上下轻滑，**绝不溢出影响下半区触控板**。
- **下半区（`Expanded(flex: 4)` — 约 40%）**：
  - 整块圆角哑光触控板，右上角极简指示灯（如拖拽锁定中显示 `DRAG` 微标）。
  - 触控时在落点处给出极克制的微弱触点反馈（可选关闭）。

### 8.3 触控板底层手势状态机（核心手感）

使用 `Listener` 直接消费原始 `PointerDownEvent` / `PointerMoveEvent` / `PointerUpEvent` / `PointerCancelEvent`，绕过 Flutter 默认 `GestureDetector` 竞技场的 100ms+ 判定延迟：

```mermaid
stateDiagram-v2
    [*] --> IDLE
    IDLE --> ONE_DOWN: 1指按下 (记录 t0, p0)
    ONE_DOWN --> ONE_MOVE: 位移 > 12px 或按住 > 250ms
    ONE_DOWN --> TWO_DOWN: 250ms 内第2指按下
    ONE_DOWN --> TAP_WAIT: 250ms 内抬起且位移 < 12px\n(启动 220ms 双击窗口)
    TAP_WAIT --> IDLE: 220ms 超时 -> 发左键单击
    TAP_WAIT --> DRAG_MAYBE: 220ms 内再次按下
    DRAG_MAYBE --> DRAGGING: 位移 > 6px -> 发 LeftDown + 触感反馈
    DRAG_MAYBE --> IDLE: 快速抬起 -> 发左键双击
    DRAGGING --> IDLE: 抬起 -> 发 LeftUp
    ONE_MOVE --> IDLE: 抬起
    TWO_DOWN --> TWO_SCROLL: 双指平均位移 > 10px -> 发 MOUSE_SCROLL
    TWO_DOWN --> IDLE: 250ms 内双指均抬起且位移 < 12px -> 发右键单击
    TWO_SCROLL --> IDLE: 全部抬起
```

- **16ms 帧合并**：在 `ONE_MOVE` / `DRAGGING` / `TWO_SCROLL` 期间，将高频触控增量累加到 `pendingDx / pendingDy`，由 16ms 周期定时器打包为单帧 `MOUSE_MOVE` / `MOUSE_SCROLL` 发送。
- **指针加速度曲线**：
  - 计算单帧速度 $v = \sqrt{\Delta x^2 + \Delta y^2}$。
  - 增益因子 $g(v) = \text{sensitivity} \times \text{clamp}(0.75 + 0.06 \cdot v^{1.25}, 0.75, 3.8)$。
  - 慢滑（$v < 3\text{px}$）精准 1:1 点小图标；快滑轻松一指跨双屏。
  - 维护浮点余数（sub-pixel accumulator），避免低速微小滑动被整数截断吞掉。

---

## 9. 分阶段实施路线图与验收标准

### Phase 1：核心架构 + LAN 直连 + USB 插线（优先落地可用 MVP）
1. 初始化 Git 仓库与 Monorepo 骨架（`desktop/` Cargo Workspace + `mobile/` Flutter 工程 + `.gitignore`）。
2. 实现 `lazydeck-protocol`（二进制/JSON 帧编解码 + HMAC-SHA256 鉴权 + 单元测试）。
3. 实现 `lazydeck-input`（macOS `CGEvent` + `AXIsProcessTrusted` 检测；Windows 11 `SendInput` 条件编译实现）。
4. 实现 `lazydeck-transport` 中的 **LAN TCP + mDNS** 与 **USB `usbmuxd`**（macOS Unix Socket + Win11 `127.0.0.1:27015`）。
5. 实现 `lazydeck-daemon`（`config.yaml` 解析 + `notify` 热重载 + 4 类动作执行 + 终端二维码打印）。
6. 实现 Flutter App（3:2 深色 OLED UI + 底层 `Listener` 触控板状态机 + `wakelock_plus` + 扫码/手动配对 + LAN & USB 双通道）。
7. **Phase 1 验收**：在 macOS 本机启动守护进程，iPhone 通过 **USB 数据线**（及局域网）连接，验证移动/点击/双击拖拽/双指滚轮、快捷键开网页/组合键/脚本、`config.yaml` 修改热重载。

### Phase 2：AWDL 类 AirDrop 点对点无线（iPhone ↔ Mac 无线终极方案）
1. 为 Flutter iOS 添加薄 Swift 插件（`NWBrowser` + `NWConnection`，`includePeerToPeer = true`）。
2. 为 Rust macOS 端添加薄 Swift `NWListener`（`includePeerToPeer = true`）桥接模块。
3. **Phase 2 验收**：在开启 AP 隔离的 Wi-Fi 环境下，不插线、不开 VPN，iPhone 无线秒连 Mac，延迟 < 10ms。

### Phase 3：BLE GATT 蓝牙 + Android USB（全平台绕开 AP 隔离）
1. Flutter 端接入 BLE Peripheral（iOS `CoreBluetooth` / Android `BluetoothGattServer`）。
2. Rust 端接入 `btleplug` Central 扫描并连接，支持 `Write Without Response` 极速鼠标帧与 `Notify` 分片配置同步。
3. 补齐 Android USB（`adb reverse`）引导脚本。
4. **Phase 3 验收**：Windows 11 + iOS/Android 在 AP 隔离 Wi-Fi 下纯无线可用。

### Phase 4：体验打磨与打包分发
- 通道优先级自动切换（USB > AWDL > LAN > BLE）、多主机列表记忆、macOS/Windows 托盘图标与开机自启、Release 二进制构建脚本。

## 10. 当前实现与平台路线边界

当前产品核心聚焦 **macOS 电脑端 + iOS 手机端** 主力体验打磨：
- **macOS 端**：提供原生菜单栏应用 `LazyDeck.app`（内置守护进程、AWDL 桥接、配对二维码内存绘制、辅助功能权限引导、实时会话状态与 `SMAppService` 登录自启），媒体键采用原生 `NSEvent` 系统硬件键注入，文本注入支持任意长度 UTF-16 无损分片，配置热重载支持符号链接追踪。
- **iOS 端**：默认自动模式按 `USB (usbmuxd) → AWDL 近场无线 (Network.framework includePeerToPeer) → LAN → BLE 备用` 优先级经挑战应答鉴权后无感切换，锁屏唤醒支持 650ms 快速探活重连；支持双模语音输入（自动标点、防丢字与取消）及顶部键盘直输 / 剪贴板一键发送。
- **Windows 10/11 端**：v0.3.0 已支持 Win32 `SendInput` 键鼠与原生系统快捷键映射、Core Audio（`MMDevice` / `IPolicyConfig`）麦克风输入设备枚举与自动回退切换、原生 C# 系统托盘应用（`LazyDeck.exe`）及 `release-windows.ps1` 一键 ZIP 成品打包。
- **未来计划（Roadmap）**：Windows 代码签名与 MSI/Winget 安装器、跨平台图形控制中心，以及 Android 端的自动 USB 隧道与原生流式语音转写。

本地回归运行 `cd mobile && flutter test` 和 `cd desktop && cargo test --locked --workspace`。
